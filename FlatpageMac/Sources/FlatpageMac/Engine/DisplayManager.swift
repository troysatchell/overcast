import AppKit
import CoreGraphics
import Foundation
import IOKit.ps

public struct DisplayDescriptor: Identifiable, Equatable, Sendable {
    public let id: CGDirectDisplayID
    public let stableKey: String
    public let name: String
    public let isBuiltIn: Bool
    public let isMain: Bool
    public let resolutionText: String
    public let backingScale: CGFloat

    public var shortName: String {
        isBuiltIn ? "Built-in" : name
    }

    public init(
        id: CGDirectDisplayID,
        stableKey: String,
        name: String,
        isBuiltIn: Bool,
        isMain: Bool,
        resolutionText: String,
        backingScale: CGFloat
    ) {
        self.id = id
        self.stableKey = stableKey
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.isMain = isMain
        self.resolutionText = resolutionText
        self.backingScale = backingScale
    }
}

/// Tracks connected displays, wake/reconfiguration events, Light/Dark system appearance, and AC/Battery power state.
@MainActor
public final class DisplayManager: ObservableObject {
    @Published public private(set) var displays: [DisplayDescriptor] = []
    @Published public private(set) var isDarkAppearance: Bool = false
    @Published public private(set) var isOnBattery: Bool = false
    @Published public private(set) var batteryPercent: Int = 100

    public var onTopologyOrEnvironmentChanged: (() -> Void)?

    private nonisolated(unsafe) var observers: [NSObjectProtocol] = []
    private nonisolated(unsafe) var powerTimer: Timer?

    public init() {
        refreshAll()
        subscribeNotifications()
    }

    deinit {
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            DistributedNotificationCenter.default().removeObserver(obs)
        }
        powerTimer?.invalidate()
    }

    public func refreshAll() {
        refreshDisplays()
        refreshAppearance()
        refreshPowerState()
    }

    public func refreshDisplays() {
        var found: [DisplayDescriptor] = []
        var seenBaseKeys: [String: Int] = [:]

        let screens = NSScreen.screens.sorted { a, b in
            let idA = (a.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            let idB = (b.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            return (CGDisplayIsMain(idA) != 0 ? 0 : 1, idA) < (CGDisplayIsMain(idB) != 0 ? 0 : 1, idB)
        }

        for screen in screens {
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let id = num.uint32Value
            let bounds = CGDisplayBounds(id)
            let isBuiltIn = CGDisplayIsBuiltin(id) != 0
            let vendor = CGDisplayVendorNumber(id)
            let model = CGDisplayModelNumber(id)
            let serial = CGDisplaySerialNumber(id)
            let baseKey = isBuiltIn ? "builtin" : "ext-\(vendor)-\(model)-\(serial)"
            let dupCount = seenBaseKeys[baseKey, default: 0]
            seenBaseKeys[baseKey] = dupCount + 1
            let stableKey = dupCount == 0 ? baseKey : "\(baseKey)-\(dupCount + 1)"

            let desc = DisplayDescriptor(
                id: id,
                stableKey: stableKey,
                name: screen.localizedName,
                isBuiltIn: isBuiltIn,
                isMain: CGDisplayIsMain(id) != 0,
                resolutionText: "\(Int(bounds.width))×\(Int(bounds.height))",
                backingScale: screen.backingScaleFactor
            )
            found.append(desc)
        }
        if found != displays {
            displays = found
        }
    }

    public func refreshAppearance() {
        let match = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        let isDark = (match == .darkAqua)
        if isDark != isDarkAppearance {
            isDarkAppearance = isDark
        }
    }

    public func refreshPowerState() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            isOnBattery = false
            batteryPercent = 100
            return
        }

        let providing = IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String?
        let onBatt = (providing == kIOPSBatteryPowerValue)
        if onBatt != isOnBattery {
            isOnBattery = onBatt
        }

        for src in sources {
            if let desc = IOPSGetPowerSourceDescription(blob, src)?.takeUnretainedValue() as? [String: Any],
               let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
               let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int, maxCap > 0 {
                batteryPercent = min(max(Int(round(Double(current) * 100.0 / Double(maxCap))), 0), 100)
                break
            }
        }
    }

    private func subscribeNotifications() {
        let nc = NotificationCenter.default
        let wnc = NSWorkspace.shared.notificationCenter
        let dnc = DistributedNotificationCenter.default()

        observers.append(nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshDisplays()
                self?.onTopologyOrEnvironmentChanged?()
            }
        })

        observers.append(wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                self?.refreshAll()
                self?.onTopologyOrEnvironmentChanged?()
            }
        })

        observers.append(wnc.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAll()
                self?.onTopologyOrEnvironmentChanged?()
            }
        })

        observers.append(dnc.addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 120_000_000)
                self?.refreshAppearance()
                self?.onTopologyOrEnvironmentChanged?()
            }
        })

        powerTimer = Timer.scheduledTimer(withTimeInterval: 20.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                let prev = self?.isOnBattery
                self?.refreshPowerState()
                if prev != self?.isOnBattery {
                    self?.onTopologyOrEnvironmentChanged?()
                }
            }
        }
    }
}
