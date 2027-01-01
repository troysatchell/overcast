import AppKit
import Combine
import CoreGraphics
import FlatpageCore
import Foundation
import ServiceManagement
import SwiftUI

/// Central coordinator uniting Day/Night Shift circadian optics, per-display overrides, flicker-free dimming, Art Mode, Focus/Limits, and Paper Home.
@MainActor
public final class FlatpageController: ObservableObject {
    private struct PersistedSettings: Codable {
        var isEnabled: Bool
        var config: OpticalConfig
        var dayConfig: OpticalConfig?
        var nightConfig: OpticalConfig?
        var displayOverrides: [String: OpticalConfig]?
        var disabledDisplayKeys: [String]?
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

    // Dedicated Daytime & Night Shift profiles (remembered independently!)
    @Published public var dayConfig: OpticalConfig = OpticalConfig.preset(.cartaDay) { didSet { persistAndApply() } }
    @Published public var nightConfig: OpticalConfig = {
        var c = OpticalConfig.preset(.amber)
        c.softwareBrightness = 0.88
        return c
    }() { didSet { persistAndApply() } }

    @Published public var schedule: CircadianSchedule = {
        let coords = CircadianSchedule.defaultCoordinates()
        return CircadianSchedule(
            isEnabled: true,
            mode: .automatic,
            basis: .sunriseSunset,
            latitude: coords.lat,
            longitude: coords.lon
        )
    }() { didSet { persistAndApply() } }

    // Backwards-compatible alias for active phase config
    public var config: OpticalConfig {
        get { resolvedGlobalConfig() }
        set {
            if isEditingNightProfile {
                nightConfig = newValue
            } else {
                dayConfig = newValue
            }
        }
    }

    // Per-display independent calibration overrides (keyed by stable monitor hardware identity)
    @Published public var displayOverrides: [String: OpticalConfig] = [:] { didSet { persistAndApply() } }
    @Published public var disabledDisplayKeys: Set<String> = [] { didSet { persistAndApply() } }
    /// `nil` = editing All Displays globally; non-nil = editing that specific display's `stableKey`.
    @Published public var selectedDisplayScope: String? = nil

    // Hardware & power options
    @Published public var useHardwareGrayscale: Bool = false { didSet { persistAndApply() } }
    @Published public var flickerFreeEnabled: Bool = false { didSet { persistAndApply() } }
    @Published public var flickerFreeOnBattery: Bool = false { didSet { persistAndApply() } }
    @Published public var disableTemporalDithering: Bool = false { didSet { persistAndApply() } }
    @Published public var pauseOnBattery: Bool = false { didSet { persistAndApply() } }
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
        let dir = appSupport.appendingPathComponent("Overcast", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("settings.json")
    }()

    public init() {
        loadSettings()
        syncLaunchAtLoginStatus()
        wireCallbacks()
        isBootstrapping = false
        applyCurrentState()
        startScheduleTimer()
    }

    deinit {
        scheduleTimer?.invalidate()
        snoozeTimer?.invalidate()
    }

    // MARK: - Day & Night Shift Resolution

    public var isEditingNightProfile: Bool {
        switch schedule.mode {
        case .day: return false
        case .night: return true
        case .automatic:
            return schedule.blendFactors().nightBlend >= 0.5
        }
    }

    public var currentNightBlend: Double {
        schedule.blendFactors().nightBlend
    }

    /// Computes the live global OpticalConfig smoothly blended across Daytime -> Night Shift -> Late Night.
    public func resolvedGlobalConfig(at date: Date = Date()) -> OpticalConfig {
        let factors = schedule.blendFactors(at: date)
        let baseDayToNight = OpticalConfig.interpolate(from: dayConfig, to: nightConfig, t: factors.nightBlend)
        if factors.lateNightBlend > 0.001 {
            var lateTarget = OpticalConfig.preset(schedule.nightPreset)
            lateTarget.softwareBrightness = min(nightConfig.softwareBrightness, lateTarget.softwareBrightness)
            return OpticalConfig.interpolate(from: baseDayToNight, to: lateTarget, t: factors.lateNightBlend)
        }
        return baseDayToNight
    }

    public var nightShiftStatusText: String {
        let b = schedule.boundaryHours()
        let factors = schedule.blendFactors()
        switch schedule.mode {
        case .day:
            return "Daytime"
        case .night:
            return "Night Shift"
        case .automatic:
            if factors.nightBlend > 0.02 && factors.nightBlend < 0.98 {
                let pct = Int(round(factors.nightBlend * 100))
                return "Shifting \(pct)%"
            } else if factors.lateNightBlend > 0.5 {
                return "Late Night · \(CircadianSchedule.formatClockHour(b.dayStart))"
            } else if factors.nightBlend >= 0.98 {
                return "Night · until \(CircadianSchedule.formatClockHour(b.dayStart))"
            } else {
                let label = schedule.basis == .sunriseSunset ? "Sunset" : "Night"
                return "\(label) \(CircadianSchedule.formatClockHour(b.eveningStart))"
            }
        }
    }

    public func setDayNightMode(_ mode: DayNightMode) {
        schedule.mode = mode
        schedule.isEnabled = (mode == .automatic)
        HotkeyAndBrightnessController.performHapticClick()
        let subtitle: String
        switch mode {
        case .day: subtitle = "\(dayConfig.presetID.displayName) · \(Int(dayConfig.warmthKelvin))K"
        case .night: subtitle = "\(nightConfig.presetID.displayName) · \(nightConfig.redOnlyMode ? "Red" : "\(Int(nightConfig.warmthKelvin))K")"
        case .automatic: subtitle = nightShiftStatusText
        }
        hotkeyController.showHUD(
            icon: mode == .day ? "sun.max" : (mode == .night ? "moon.fill" : "sun.horizon"),
            title: mode == .day ? "Daytime" : (mode == .night ? "Night Shift" : "Auto Day / Night"),
            subtitle: subtitle
        )
    }

    public func toggleDayNightQuick() {
        let nextMode: DayNightMode = isEditingNightProfile ? .day : .night
        setDayNightMode(nextMode)
    }

    // MARK: - Per-Display Optical Configuration Helpers

    public var selectedDisplayDescriptor: DisplayDescriptor? {
        guard let key = selectedDisplayScope else { return nil }
        return displayManager.displays.first { $0.stableKey == key }
    }

    /// Returns the live rendered OpticalConfig for a display, applying smooth Night Shift delta onto custom monitor overrides.
    public func effectiveConfig(for display: DisplayDescriptor, at date: Date = Date()) -> OpticalConfig {
        let resolvedGlobal = resolvedGlobalConfig(at: date)
        guard let customBase = displayOverrides[display.stableKey] else {
            return resolvedGlobal
        }
        let factors = schedule.blendFactors(at: date)
        if factors.nightBlend > 0.001 {
            return OpticalConfig.applyingPhaseShift(to: customBase, from: dayConfig, to: resolvedGlobal)
        }
        return customBase
    }

    public func effectiveConfig(forKey key: String?) -> OpticalConfig {
        guard let key else {
            return isEditingNightProfile ? nightConfig : dayConfig
        }
        return displayOverrides[key] ?? resolvedGlobalConfig()
    }

    public func hasCustomOverride(for key: String) -> Bool {
        displayOverrides[key] != nil
    }

    /// Reads or writes the optical config for the currently selected scope (`All Displays` in current Day/Night phase, or one specific monitor).
    public var activeEditingConfig: OpticalConfig {
        get { effectiveConfig(forKey: selectedDisplayScope) }
        set { setConfig(newValue, forKey: selectedDisplayScope) }
    }

    public func setConfig(_ newConfig: OpticalConfig, forKey key: String?) {
        if let key {
            displayOverrides[key] = newConfig
        } else if isEditingNightProfile {
            nightConfig = newConfig
        } else {
            dayConfig = newConfig
        }
    }

    public func updateConfig(forKey key: String?, _ mutate: (inout OpticalConfig) -> Void) {
        var next = effectiveConfig(forKey: key)
        mutate(&next)
        setConfig(next, forKey: key)
    }

    public func resetDisplayOverride(forKey key: String) {
        displayOverrides.removeValue(forKey: key)
        HotkeyAndBrightnessController.performHapticClick()
    }

    public func syncAllDisplays(to sourceKey: String? = nil) {
        let target = effectiveConfig(forKey: sourceKey ?? selectedDisplayScope)
        setConfig(target, forKey: nil)
        displayOverrides.removeAll()
        HotkeyAndBrightnessController.performHapticClick()
    }

    public func isDisplayEnabled(_ display: DisplayDescriptor) -> Bool {
        !disabledDisplayKeys.contains(display.stableKey)
    }

    public func toggleDisplay(_ display: DisplayDescriptor) {
        if disabledDisplayKeys.contains(display.stableKey) {
            disabledDisplayKeys.remove(display.stableKey)
        } else {
            disabledDisplayKeys.insert(display.stableKey)
        }
    }

    // MARK: - Presets & Optical Actions

    public func selectPreset(_ presetID: PaperPresetID, forKey targetKey: String? = nil, useSelectedScope: Bool = true) {
        let key = useSelectedScope ? (targetKey ?? selectedDisplayScope) : targetKey
        let current = effectiveConfig(forKey: key)
        var next = OpticalConfig.preset(presetID)
        next.softwareBrightness = current.softwareBrightness
        next.deskLamp = current.deskLamp
        next.deskLampIntensity = current.deskLampIntensity
        setConfig(next, forKey: key)
        if !isEnabled { isEnabled = true }
        HotkeyAndBrightnessController.performHapticClick()
    }

    public func setTexture(_ texture: PaperTextureKind, forDarkMode: Bool? = nil, forKey key: String? = nil, useSelectedScope: Bool = true) {
        let resolvedKey = useSelectedScope ? (key ?? selectedDisplayScope) : key
        let isDark = forDarkMode ?? displayManager.isDarkAppearance
        updateConfig(forKey: resolvedKey) { next in
            if isDark && next.adaptTextureToAppearance {
                next.darkProfile.texture = texture
                if next.darkProfile.opacity < 0.02 { next.darkProfile.opacity = 0.08 }
            } else {
                next.lightProfile.texture = texture
                if next.lightProfile.opacity < 0.02 { next.lightProfile.opacity = 0.06 }
            }
        }
        HotkeyAndBrightnessController.performHapticClick()
    }

    public func setTextureOpacity(_ opacity: Double, forDarkMode: Bool? = nil, forKey key: String? = nil, useSelectedScope: Bool = true) {
        let resolvedKey = useSelectedScope ? (key ?? selectedDisplayScope) : key
        let isDark = forDarkMode ?? displayManager.isDarkAppearance
        updateConfig(forKey: resolvedKey) { next in
            if isDark && next.adaptTextureToAppearance {
                next.darkProfile.opacity = AppearanceTextureProfile.clampOpacity(opacity)
            } else {
                next.lightProfile.opacity = AppearanceTextureProfile.clampOpacity(opacity)
            }
        }
    }

    public func toggleMaster() {
        isEnabled.toggle()
        isTrueColorPeek = false
        snoozeUntil = nil
        HotkeyAndBrightnessController.performHapticClick()
        hotkeyController.showHUD(
            icon: isEnabled ? "cloud.fill" : "sun.max",
            title: isEnabled ? "Overcast On" : "Overcast Off",
            subtitle: isEnabled ? resolvedGlobalConfig().presetID.fullLabel : "True display restored"
        )
    }

    public func toggleTrueColorPeek() {
        isTrueColorPeek.toggle()
        HotkeyAndBrightnessController.performHapticClick()
        hotkeyController.showHUD(
            icon: isTrueColorPeek ? "eye" : "cloud.fill",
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
        if let key = selectedDisplayScope {
            updateConfig(forKey: key) { next in
                next.softwareBrightness = min(max(next.softwareBrightness + delta, 0.15), 1.0)
            }
        } else {
            updateConfig(forKey: nil) { next in
                next.softwareBrightness = min(max(next.softwareBrightness + delta, 0.15), 1.0)
            }
            for k in Array(displayOverrides.keys) {
                if var ov = displayOverrides[k] {
                    ov.softwareBrightness = min(max(ov.softwareBrightness + delta, 0.15), 1.0)
                    displayOverrides[k] = ov
                }
            }
        }
        if !flickerFreeEnabled {
            flickerFreeEnabled = true
        }
        let targetBrightness = activeEditingConfig.softwareBrightness
        let pct = Int(round(targetBrightness * 100))
        let scopeName = selectedDisplayDescriptor?.shortName ?? "All Displays"
        hotkeyController.showHUD(
            icon: "sun.min",
            title: "Brightness \(pct)%",
            subtitle: "\(scopeName) · Software Dimming",
            progress: targetBrightness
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
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Overcast Settings"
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
        let phaseTag = isEditingNightProfile ? "Night · " : ""
        return "\(phaseTag)\(activeEditingConfig.presetID.displayName)"
    }

    public func applyCurrentState() {
        if let scope = selectedDisplayScope, !displayManager.displays.contains(where: { $0.stableKey == scope }) {
            selectedDisplayScope = nil
        }

        let pausedByBattery = pauseOnBattery && displayManager.isOnBattery
        let effectivelyActive = isEnabled && !isTrueColorPeek && !isSnoozedNow && !pausedByBattery && !appRuleMonitor.isPausedByAppRule

        if !effectivelyActive {
            overlayController.hideAll()
            gammaController.restoreAll()
            return
        }

        let now = Date()
        let allIDs = displayManager.displays.map(\.id)
        var configsByDisplay: [CGDirectDisplayID: OpticalConfig] = [:]
        for d in displayManager.displays where isDisplayEnabled(d) {
            configsByDisplay[d.id] = effectiveConfig(for: d, at: now)
        }

        let flickerHardware = flickerFreeEnabled && (!displayManager.isOnBattery || flickerFreeOnBattery)
        let allEnabledAndMono = !allIDs.isEmpty
            && configsByDisplay.count == allIDs.count
            && configsByDisplay.values.allSatisfy { $0.saturation < 0.02 }

        gammaController.apply(
            configsByDisplay: configsByDisplay,
            allDisplayIDs: allIDs,
            useHardwareGrayscale: useHardwareGrayscale,
            flickerFreeEnabled: flickerHardware,
            disableTemporalDithering: disableTemporalDithering
        )

        overlayController.sync(
            configsByDisplay: configsByDisplay,
            isDarkAppearance: displayManager.isDarkAppearance,
            skipBackdropDesaturation: useHardwareGrayscale && allEnabledAndMono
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
            case .toggleDayNightShift:
                self.toggleDayNightQuick()
            }
        }

        displayManager.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        appRuleMonitor.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send(); self?.saveSettings() }.store(in: &cancellables)
        artModeController.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send(); self?.saveSettings() }.store(in: &cancellables)
        focusEngine.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
    }

    private func startScheduleTimer() {
        // Re-evaluates smooth twilight ramp every 60 seconds when in Auto mode
        scheduleTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.schedule.mode == .automatic else { return }
                self.objectWillChange.send()
                self.applyCurrentState()
            }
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
            config: dayConfig,
            dayConfig: dayConfig,
            nightConfig: nightConfig,
            displayOverrides: displayOverrides,
            disabledDisplayKeys: Array(disabledDisplayKeys),
            schedule: schedule,
            useHardwareGrayscale: useHardwareGrayscale,
            flickerFreeEnabled: flickerFreeEnabled,
            flickerFreeOnBattery: flickerFreeOnBattery,
            disableTemporalDithering: disableTemporalDithering,
            pauseOnBattery: pauseOnBattery,
            disabledDisplayIDs: [],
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
        dayConfig = blob.dayConfig ?? blob.config
        if let savedNight = blob.nightConfig {
            nightConfig = savedNight
        }
        displayOverrides = blob.displayOverrides ?? [:]
        disabledDisplayKeys = Set(blob.disabledDisplayKeys ?? [])
        schedule = blob.schedule
        useHardwareGrayscale = blob.useHardwareGrayscale
        flickerFreeEnabled = blob.flickerFreeEnabled
        flickerFreeOnBattery = blob.flickerFreeOnBattery
        disableTemporalDithering = blob.disableTemporalDithering
        pauseOnBattery = blob.pauseOnBattery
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
