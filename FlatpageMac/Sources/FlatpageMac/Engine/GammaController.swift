import CoreGraphics
import Darwin
import FlatpageCore
import Foundation
import IOKit

/// Crash-safe hardware display LUT, Flicker-Free backlight, Hardware Grayscale, and Apple Silicon Temporal Dithering controller.
@MainActor
public final class GammaController {
    private struct ActiveSessionMarker: Codable {
        var savedBuiltinBrightness: Float?
        var disabledDither: Bool
        var forcedGrayscale: Bool
    }

    private let markerURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("Overcast", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("active_session.json")
    }()

    private var savedBuiltinBrightness: Float?
    private var isFlickerFreeHardwareActive = false
    private var isDitherDisabled = false
    private var isHardwareGrayscaleActive = false
    private var hasModifiedDisplays = false

    // Dynamic framework function pointers verified in Phase 0 macOS 26.5.1 spike
    private static let forceToGrayFn: (@convention(c) (Bool) -> Void)? = {
        guard let h = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
              let sym = dlsym(h, "CGDisplayForceToGray") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) (Bool) -> Void).self)
    }()

    private static let getBrightnessFn: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32)? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let sym = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self)
    }()

    private static let setBrightnessFn: (@convention(c) (CGDirectDisplayID, Float) -> Int32)? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let sym = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self)
    }()

    public init() {
        recoverFromDirtyCrashIfNeeded()
        installSignalHandlers()
    }

    /// Restores any display state left behind by a prior SIGKILL / power crash.
    private func recoverFromDirtyCrashIfNeeded() {
        guard FileManager.default.fileExists(atPath: markerURL.path),
              let data = try? Data(contentsOf: markerURL),
              let marker = try? JSONDecoder().decode(ActiveSessionMarker.self, from: data) else {
            return
        }
        CGDisplayRestoreColorSyncSettings()
        if marker.forcedGrayscale {
            Self.forceToGrayFn?(false)
        }
        if marker.disabledDither {
            Self.setTemporalDithering(enabled: true)
        }
        if let origBrightness = marker.savedBuiltinBrightness, let builtinID = Self.builtInDisplayID() {
            _ = Self.setBrightnessFn?(builtinID, origBrightness)
        }
        try? FileManager.default.removeItem(at: markerURL)
    }

    private func installSignalHandlers() {
        // Async-signal-safe immediate ColorSync restore on SIGTERM / SIGINT
        signal(SIGTERM) { _ in
            CGDisplayRestoreColorSyncSettings()
            _exit(0)
        }
        signal(SIGINT) { _ in
            CGDisplayRestoreColorSyncSettings()
            _exit(0)
        }
    }

    /// Applies an independent optical LUT per display, resets disabled displays to identity, and syncs flicker-free + dithering.
    public func apply(
        configsByDisplay: [CGDirectDisplayID: OpticalConfig],
        allDisplayIDs: [CGDirectDisplayID],
        useHardwareGrayscale: Bool,
        flickerFreeEnabled: Bool,
        disableTemporalDithering: Bool
    ) {
        if configsByDisplay.isEmpty {
            restoreAll()
            return
        }

        // 1. Hardware backlight for Flicker-Free software dimming (keep built-in LED at 100%, dim via LUT)
        if flickerFreeEnabled {
            enableFlickerFreeBacklightIfNeeded()
        } else {
            restoreBuiltinBrightnessIfNeeded()
        }

        // 2. Apple Silicon temporal dithering toggle (IOMobileFramebuffer enableDither)
        if disableTemporalDithering != isDitherDisabled {
            Self.setTemporalDithering(enabled: !disableTemporalDithering)
            isDitherDisabled = disableTemporalDithering
        }

        // 3. Optional system hardware monochrome switch (only when ALL displays are enabled and at 0% saturation)
        let allEnabledAndMono = !allDisplayIDs.isEmpty
            && configsByDisplay.count == allDisplayIDs.count
            && configsByDisplay.values.allSatisfy { $0.saturation < 0.02 }
        let wantHWGray = useHardwareGrayscale && allEnabledAndMono
        if wantHWGray != isHardwareGrayscaleActive {
            Self.forceToGrayFn?(wantHWGray)
            isHardwareGrayscaleActive = wantHWGray
        }

        // 4. Independent per-display 256-entry RGB Gamma LUT
        let identityTable = GammaTable.identity(size: 256)
        for displayID in allDisplayIDs {
            let table: GammaTable
            if let displayConfig = configsByDisplay[displayID] {
                table = GammaCurve.generate(config: displayConfig, size: 256)
            } else {
                table = identityTable
            }
            CGSetDisplayTransferByTable(
                displayID,
                UInt32(table.size),
                table.red,
                table.green,
                table.blue
            )
        }

        hasModifiedDisplays = true
        persistActiveMarker()
    }

    /// Immediately restores all displays, hardware backlight, dithering, and grayscale to stock macOS defaults.
    public func restoreAll() {
        CGDisplayRestoreColorSyncSettings()
        if isHardwareGrayscaleActive {
            Self.forceToGrayFn?(false)
            isHardwareGrayscaleActive = false
        }
        if isDitherDisabled {
            Self.setTemporalDithering(enabled: true)
            isDitherDisabled = false
        }
        restoreBuiltinBrightnessIfNeeded()
        hasModifiedDisplays = false
        try? FileManager.default.removeItem(at: markerURL)
    }

    /// Reads current built-in display brightness (0...1), if available.
    public func currentBuiltinBrightness() -> Float? {
        guard let id = Self.builtInDisplayID(), let fn = Self.getBrightnessFn else { return nil }
        var val: Float = 0
        return fn(id, &val) == 0 ? val : nil
    }

    private func enableFlickerFreeBacklightIfNeeded() {
        guard !isFlickerFreeHardwareActive,
              let id = Self.builtInDisplayID(),
              let getFn = Self.getBrightnessFn,
              let setFn = Self.setBrightnessFn else { return }
        var cur: Float = 0.75
        if getFn(id, &cur) == 0 {
            savedBuiltinBrightness = cur
        }
        _ = setFn(id, 1.0)
        isFlickerFreeHardwareActive = true
    }

    private func restoreBuiltinBrightnessIfNeeded() {
        guard isFlickerFreeHardwareActive else { return }
        if let saved = savedBuiltinBrightness,
           let id = Self.builtInDisplayID(),
           let setFn = Self.setBrightnessFn {
            _ = setFn(id, saved)
        }
        savedBuiltinBrightness = nil
        isFlickerFreeHardwareActive = false
    }

    private func persistActiveMarker() {
        let marker = ActiveSessionMarker(
            savedBuiltinBrightness: savedBuiltinBrightness,
            disabledDither: isDitherDisabled,
            forcedGrayscale: isHardwareGrayscaleActive
        )
        if let data = try? JSONEncoder().encode(marker) {
            try? data.write(to: markerURL, options: .atomic)
        }
    }

    private static func builtInDisplayID() -> CGDirectDisplayID? {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        guard count > 0 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.first { CGDisplayIsBuiltin($0) != 0 }
    }

    /// Toggles `enableDither` across all Apple Silicon `IOMobileFramebuffer` services (verified kr=0 on macOS 26.5.1).
    private static func setTemporalDithering(enabled: Bool) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebuffer"), &iterator) == KERN_SUCCESS else {
            return
        }
        defer { IOObjectRelease(iterator) }
        let value: CFBoolean = enabled ? kCFBooleanTrue : kCFBooleanFalse
        while case let service = IOIteratorNext(iterator), service != 0 {
            _ = IORegistryEntrySetCFProperty(service, "enableDither" as CFString, value)
            IOObjectRelease(service)
        }
    }
}
