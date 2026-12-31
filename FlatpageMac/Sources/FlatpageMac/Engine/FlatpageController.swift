import AppKit
import Combine
import CoreGraphics
import FlatpageCore
import Foundation
import ServiceManagement
import SwiftUI

/// Central coordinator uniting all optical, flicker-free, circadian, Art Mode, Focus/Limits, and Paper Home subsystems.
@MainActor
public final class FlatpageController: ObservableObject {
    private struct PersistedSettings: Codable {
        var isEnabled: Bool
        var config: OpticalConfig
        var schedule: CircadianSchedule
        var useHardwareGrayscale: Bool
        var flickerFreeEnabled: Bool
        var flickerFreeOnBattery: Bool
        var disableTemporalDithering: Bool
        var pauseOnBattery: Bool
        var disabledDisplayIDs: [UInt32]
        var appRuleMode: AppRuleMode
        var excludedApps: [AppRuleEntry]
        var allowedApps: [AppRuleEntry]
        var artIdleEnabled: Bool
        var artIdleMinutes: Int
        var artStyle: ArtStyle
        var artPieceID: String
    }

    // Master optical state
    @Published public var isEnabled: Bool = true { didSet { persistAndApply() } }
    @Published public var isTrueColorPeek: Bool = false { didSet { applyCurrentState() } }
    @Published public var snoozeUntil: Date? = nil { didSet { applyCurrentState() } }
    @Published public var config: OpticalConfig = OpticalConfig.preset(.cartaDay) { didSet { persistAndApply() } }
    @Published public var schedule: CircadianSchedule = CircadianSchedule() { didSet { evaluateScheduleIfNeeded(); persistAndApply() } }

    // Hardware & power options
    @Published public var useHardwareGrayscale: Bool = false { didSet { persistAndApply() } }
    @Published public var flickerFreeEnabled: Bool = false { didSet { persistAndApply() } }
    @Published public var flickerFreeOnBattery: Bool = false { didSet { persistAndApply() } }
    @Published public var disableTemporalDithering: Bool = false { didSet { persistAndApply() } }
    @Published public var pauseOnBattery: Bool = false { didSet { persistAndApply() } }
    @Published public var disabledDisplayIDs: Set<CGDirectDisplayID> = [] { didSet { persistAndApply() } }
    @Published public var launchAtLogin: Bool = false

    // Paper Home shell state
    @Published public private(set) var isPaperHomeOpen: Bool = false

    // Subsystems
    public let gammaController = GammaController()
    public let overlayController = OverlayWindowController()
    public let displayManager = DisplayManager()
    public let appRuleMonitor = AppRuleMonitor()
    public let artModeController = ArtModeController()
    public let hotkeyController = HotkeyAndBrightnessController()
    public let focusEngine = FocusLimitsEngine()
    public let libraryStore = LibraryAndNotesStore()

    private var paperHomeController: PaperHomeWindowController?
    private var settingsWindow: NSWindow?
    private nonisolated(unsafe) var scheduleTimer: Timer?
    private nonisolated(unsafe) var snoozeTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []
    private var isBootstrapping = true

    private let settingsURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("Flatpage", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("settings.json")
    }()

    public init() {
        loadSettings()
        syncLaunchAtLoginStatus()
        wireCallbacks()
        isBootstrapping = false
        evaluateScheduleIfNeeded()
        applyCurrentState()
        startScheduleTimer()
    }

    deinit {
        scheduleTimer?.invalidate()
        snoozeTimer?.invalidate()
    }

    // MARK: - Presets & Optical Actions

    public func selectPreset(_ presetID: PaperPresetID) {
        let currentBrightness = config.softwareBrightness
        let currentLamp = config.deskLamp
        let currentLampIntensity = config.deskLampIntensity
        var next = OpticalConfig.preset(presetID)
        next.softwareBrightness = currentBrightness
        next.deskLamp = currentLamp
        next.deskLampIntensity = currentLampIntensity
        config = next
        if !isEnabled { isEnabled = true }
        HotkeyAndBrightnessController.performHapticClick()
    }

    public func setTexture(_ texture: PaperTextureKind, forDarkMode: Bool? = nil) {
        let isDark = forDarkMode ?? displayManager.isDarkAppearance
        var next = config
        if isDark && next.adaptTextureToAppearance {
            next.darkProfile.texture = texture
            if next.darkProfile.opacity < 0.02 { next.darkProfile.opacity = 0.08 }
        } else {
            next.lightProfile.texture = texture
            if next.lightProfile.opacity < 0.02 { next.lightProfile.opacity = 0.06 }
        }
        config = next
        HotkeyAndBrightnessController.performHapticClick()
    }

    public func setTextureOpacity(_ opacity: Double, forDarkMode: Bool? = nil) {
        let isDark = forDarkMode ?? displayManager.isDarkAppearance
        var next = config
        if isDark && next.adaptTextureToAppearance {
            next.darkProfile.opacity = AppearanceTextureProfile.clampOpacity(opacity)
        } else {
            next.lightProfile.opacity = AppearanceTextureProfile.clampOpacity(opacity)
        }
        config = next
    }

    public func toggleDisplay(_ id: CGDirectDisplayID) {
        if disabledDisplayIDs.contains(id) {
            disabledDisplayIDs.remove(id)
        } else {
            disabledDisplayIDs.insert(id)
        }
    }

    public func isDisplayEnabled(_ id: CGDirectDisplayID) -> Bool {
        !disabledDisplayIDs.contains(id)
    }

    public func toggleMaster() {
        isEnabled.toggle()
        isTrueColorPeek = false
        snoozeUntil = nil
        HotkeyAndBrightnessController.performHapticClick()
        hotkeyController.showHUD(
            icon: isEnabled ? "doc.plaintext" : "sun.max",
            title: isEnabled ? "Flatpage On" : "Flatpage Off",
            subtitle: isEnabled ? config.presetID.fullLabel : "True display restored"
        )
    }

    public func toggleTrueColorPeek() {
        isTrueColorPeek.toggle()
        HotkeyAndBrightnessController.performHapticClick()
        hotkeyController.showHUD(
            icon: isTrueColorPeek ? "eye" : "doc.plaintext",
            title: isTrueColorPeek ? "True Color Peek" : "Paper Restored",
            subtitle: "⌃⌥⌘⎋ to switch back"
        )
    }

    public func snooze(minutes: Int) {
        let until = Date().addingTimeInterval(TimeInterval(minutes * 60))
        snoozeUntil = until
        snoozeTimer?.invalidate()
        snoozeTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60) + 1.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.snoozeUntil = nil
            }
        }
        hotkeyController.showHUD(icon: "moon.zzz", title: "Snoozed \(minutes) min", subtitle: "Paper returns automatically")
    }

    public func cancelSnooze() {
        snoozeTimer?.invalidate()
        snoozeUntil = nil
    }

    public func stepSoftwareBrightness(delta: Double) {
        var next = config
        next.softwareBrightness = min(max(next.softwareBrightness + delta, 0.15), 1.0)
        config = next
        if !flickerFreeEnabled {
            flickerFreeEnabled = true
        }
        let pct = Int(round(config.softwareBrightness * 100))
        hotkeyController.showHUD(
            icon: "sun.min",
            title: "Brightness \(pct)%",
            subtitle: flickerFreeEnabled ? "Flicker-Free Software Dimming" : "Software Dimming",
            progress: config.softwareBrightness
        )
    }

    // MARK: - Paper Home & Settings Windows

    public func togglePaperHome() {
        if isPaperHomeOpen {
            closePaperHome()
        } else {
            openPaperHome()
        }
    }

    public func openPaperHome() {
        HotkeyAndBrightnessController.performHapticClick()
        if paperHomeController == nil {
            paperHomeController = PaperHomeWindowController(controller: self)
        }
        paperHomeController?.show()
        isPaperHomeOpen = true
    }

    public func closePaperHome() {
        HotkeyAndBrightnessController.performHapticClick()
        paperHomeController?.hide()
        isPaperHomeOpen = false
    }

    public func openSettingsWindow(initialTab: SettingsTab = .display) {
        let view = SettingsWindowView(controller: self, initialTab: initialTab)
        if let existing = settingsWindow {
            existing.contentView = NSHostingView(rootView: view)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 580),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Flatpage Settings"
        win.center()
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: view)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = win
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = enabled
        } catch {
            syncLaunchAtLoginStatus()
        }
    }

    private func syncLaunchAtLoginStatus() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    // MARK: - Core Optical Pipeline

    public var isSnoozedNow: Bool {
        guard let snoozeUntil else { return false }
        return snoozeUntil > Date()
    }

    public var activeStatusSummary: String {
        if !isEnabled { return "Off" }
        if isTrueColorPeek { return "True Color Peek" }
        if isSnoozedNow { return "Snoozed" }
        if pauseOnBattery && displayManager.isOnBattery { return "Paused on Battery" }
        if appRuleMonitor.isPausedByAppRule { return "Paused for \(appRuleMonitor.frontmostAppName)" }
        return config.presetID.displayName
    }

    public func applyCurrentState() {
        let pausedByBattery = pauseOnBattery && displayManager.isOnBattery
        let effectivelyActive = isEnabled && !isTrueColorPeek && !isSnoozedNow && !pausedByBattery && !appRuleMonitor.isPausedByAppRule

        if !effectivelyActive {
            overlayController.hideAll()
            gammaController.restoreAll()
            return
        }

        let allIDs = displayManager.displays.map(\.id)
        let enabledIDs = Set(allIDs.filter { !disabledDisplayIDs.contains($0) })
        let flickerHardware = flickerFreeEnabled && (!displayManager.isOnBattery || flickerFreeOnBattery)

        gammaController.apply(
            config: config,
            enabledDisplayIDs: enabledIDs,
            allDisplayIDs: allIDs,
            useHardwareGrayscale: useHardwareGrayscale,
            flickerFreeEnabled: flickerHardware,
            disableTemporalDithering: disableTemporalDithering
        )

        overlayController.sync(
            config: config,
            enabledDisplayIDs: enabledIDs,
            isDarkAppearance: displayManager.isDarkAppearance,
            skipBackdropDesaturation: useHardwareGrayscale && config.saturation < 0.02
        )
    }

    /// Crash-safe shutdown called on `applicationWillTerminate` and Emergency Restore button.
    public func shutdownCleanly() {
        artModeController.dismiss()
        focusEngine.dismissShield()
        overlayController.hideAll()
        gammaController.restoreAll()
        saveSettings()
        focusEngine.saveState()
        libraryStore.saveMetadata()
    }

    // MARK: - Wiring & Persistence

    private func wireCallbacks() {
        displayManager.onTopologyOrEnvironmentChanged = { [weak self] in
            self?.applyCurrentState()
        }

        appRuleMonitor.onRuleEvaluationChanged = { [weak self] in
            self?.applyCurrentState()
        }

        focusEngine.onGoHomeRequested = { [weak self] in
            self?.openPaperHome()
        }

        hotkeyController.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggleFlatpage:
                self.toggleMaster()
            case .quickTrueColorPeek:
                self.toggleTrueColorPeek()
            case .togglePaperHome:
                self.togglePaperHome()
            case .launchArtMode:
                if self.artModeController.isPresenting {
                    self.artModeController.dismiss()
                } else {
                    self.artModeController.presentNow()
                }
            case .brightnessDown:
                self.stepSoftwareBrightness(delta: -0.0625)
            case .brightnessUp:
                self.stepSoftwareBrightness(delta: 0.0625)
            }
        }

        // Forward nested ObservableObject changes so MenuBarExtra updates smoothly
        displayManager.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        appRuleMonitor.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send(); self?.saveSettings() }.store(in: &cancellables)
        artModeController.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send(); self?.saveSettings() }.store(in: &cancellables)
        focusEngine.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
    }

    private func startScheduleTimer() {
        scheduleTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateScheduleIfNeeded()
            }
        }
    }

    public func evaluateScheduleIfNeeded() {
        guard schedule.isEnabled else { return }
        let targetPreset = schedule.activePreset()
        if config.presetID != targetPreset {
            selectPreset(targetPreset)
        }
    }

    private func persistAndApply() {
        guard !isBootstrapping else { return }
        saveSettings()
        applyCurrentState()
    }

    public func saveSettings() {
        let blob = PersistedSettings(
            isEnabled: isEnabled,
            config: config,
            schedule: schedule,
            useHardwareGrayscale: useHardwareGrayscale,
            flickerFreeEnabled: flickerFreeEnabled,
            flickerFreeOnBattery: flickerFreeOnBattery,
            disableTemporalDithering: disableTemporalDithering,
            pauseOnBattery: pauseOnBattery,
            disabledDisplayIDs: Array(disabledDisplayIDs),
            appRuleMode: appRuleMonitor.mode,
            excludedApps: appRuleMonitor.excludedApps,
            allowedApps: appRuleMonitor.allowedApps,
            artIdleEnabled: artModeController.isIdleTriggerEnabled,
            artIdleMinutes: artModeController.idleTimeoutMinutes,
            artStyle: artModeController.selectedStyle,
            artPieceID: artModeController.selectedPieceID
        )
        if let data = try? JSONEncoder().encode(blob) {
            try? data.write(to: settingsURL, options: .atomic)
        }
    }

    private func loadSettings() {
        guard let data = try? Data(contentsOf: settingsURL),
              let blob = try? JSONDecoder().decode(PersistedSettings.self, from: data) else {
            return
        }
        isEnabled = blob.isEnabled
        config = blob.config
        schedule = blob.schedule
        useHardwareGrayscale = blob.useHardwareGrayscale
        flickerFreeEnabled = blob.flickerFreeEnabled
        flickerFreeOnBattery = blob.flickerFreeOnBattery
        disableTemporalDithering = blob.disableTemporalDithering
        pauseOnBattery = blob.pauseOnBattery
        disabledDisplayIDs = Set(blob.disabledDisplayIDs)
        appRuleMonitor.mode = blob.appRuleMode
        appRuleMonitor.excludedApps = blob.excludedApps
        appRuleMonitor.allowedApps = blob.allowedApps
        artModeController.isIdleTriggerEnabled = blob.artIdleEnabled
        artModeController.idleTimeoutMinutes = blob.artIdleMinutes
        artModeController.selectedStyle = blob.artStyle
        artModeController.selectedPieceID = blob.artPieceID
    }
}

public enum SettingsTab: String, CaseIterable, Identifiable {
    case display = "Display & Textures"
    case focus = "Focus & Limits"
    case apps = "Apps & Displays"
    case art = "Art Mode"
    case system = "Shortcuts & iOS"

    public var id: String { rawValue }
}
