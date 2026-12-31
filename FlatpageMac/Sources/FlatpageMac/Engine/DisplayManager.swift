import AppKit
import CoreGraphics
import Foundation
import IOKit.ps

public struct DisplayDescriptor: Identifiable, Equatable, Sendable {
    public let id: CGDirectDisplayID
    public let name: String
    public let isBuiltIn: Bool
    public let isMain: Bool
    public let resolutionText: String
    public let backingScale: CGFloat

    public init(id: CGDirectDisplayID, name: String, isBuiltIn: Bool, isMain: Bool, resolutionText: String, backingScale: CGFloat) {
        self.id = id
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
        for screen in NSScreen.screens {
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let id = num.uint32Value
            let bounds = CGDisplayBounds(id)
            let desc = DisplayDescriptor(
                id: id,
                name: screen.localizedName,
                isBuiltIn: CGDisplayIsBuiltin(id) != 0,
                isMain: CGDisplayIsMain(id) != 0,
                resolutionText: "\(Int(bounds.width))×\(Int(bounds.height))",
                backingScale: screen.backingScaleFactor
            )
            found.append(desc)
        }
        found.sort { ($0.isMain ? 0 : 1, $0.id) < ($1.isMain ? 0 : 1, $1.id) }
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
                // Small delay lets WindowServer finish display wake handoff before re-applying LUT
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
