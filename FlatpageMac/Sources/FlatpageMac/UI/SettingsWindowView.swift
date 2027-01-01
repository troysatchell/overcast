import AppKit
import FlatpageCore
import SwiftUI

/// Full 5-tab Settings window covering every Phos, Phos Lite, Paperman, and Flatpage control.
public struct SettingsWindowView: View {
    @ObservedObject var controller: FlatpageController
    @State private var selectedTab: SettingsTab

    // Focus & Limits form states
    @State private var focusDurationMinutes: Int = 25
    @State private var focusStrict: Bool = false
    @State private var newBlockedDomain: String = ""
    @State private var newPasscode: String = ""
    @State private var verifyPasscodeInput: String = ""
    @State private var passcodeFeedback: String = ""
    @State private var hostsStatusNote: String = ""

    public init(controller: FlatpageController, initialTab: SettingsTab = .display) {
        self.controller = controller
        self._selectedTab = State(initialValue: initialTab)
    }

    public var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: $selectedTab) { tab in
                Label(tab.rawValue, systemImage: icon(for: tab))
                    .tag(tab)
            }
            .navigationSplitViewColumnWidth(185)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch selectedTab {
                    case .display: displayTab
                    case .focus: focusTab
                    case .apps: appsAndDisplaysTab
                    case .art: artModeTab
                    case .system: systemTab
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 740, minHeight: 540)
    }

    private func icon(for tab: SettingsTab) -> String {
        switch tab {
        case .display: return "doc.plaintext"
        case .focus: return "hourglass"
        case .apps: return "display.2"
        case .art: return "photo.artframe"
        case .system: return "command"
        }
    }

    // MARK: - Tab 1: Display, Textures, Desk Lamp, Circadian & Flicker-Free

    private var displayTab: some View {
        VStack(alignment: .leading, spacing: 22) {
            // Daytime & Night Shift Schedule + Independent Profiles (front and center!)
            sectionHeader("Daytime & Night Shift", subtitle: "Maintain separate calm paper settings for daylight vs. evening, with smooth twilight ramping across all connected displays.")

            GroupBox("Schedule & Twilight Transition") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Picker("Active Mode", selection: Binding(
                            get: { controller.schedule.mode },
                            set: { controller.setDayNightMode($0) }
                        )) {
                            Text("Auto (Scheduled)").tag(DayNightMode.automatic)
                            Text("Daytime").tag(DayNightMode.day)
                            Text("Night Shift").tag(DayNightMode.night)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 310)

                        Spacer()

                        Text(controller.nightShiftStatusText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    if controller.schedule.mode == .automatic {
                        HStack(spacing: 14) {
                            Picker("Schedule", selection: $controller.schedule.basis) {
                                Text("Local Sunrise → Sunset (Offline)").tag(ScheduleBasis.sunriseSunset)
                                Text("Custom Hours").tag(ScheduleBasis.customHours)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 340)

                            Picker("Fade", selection: $controller.schedule.transitionMinutes) {
                                Text("Instant").tag(0)
                                Text("15 min").tag(15)
                                Text("30 min").tag(30)
                                Text("60 min").tag(60)
                            }
                            .frame(width: 145)
                        }

                        if controller.schedule.basis == .customHours {
                            HStack(spacing: 16) {
                                Stepper("Day: \(controller.schedule.dayStartHour):00", value: $controller.schedule.dayStartHour, in: 4...12)
                                Stepper("Night Shift: \(controller.schedule.eveningStartHour):00", value: $controller.schedule.eveningStartHour, in: 14...22)
                                Stepper("Late Night: \(controller.schedule.nightStartHour):\(String(format: "%02d", controller.schedule.nightStartMinute))", value: $controller.schedule.nightStartHour, in: 19...23)
                            }
                        } else {
                            let solar = CircadianSchedule.solarHours(date: Date(), latitude: controller.schedule.latitude, longitude: controller.schedule.longitude)
                            HStack(spacing: 10) {
                                Text("Lat:").font(.caption)
                                TextField("40.71", value: $controller.schedule.latitude, format: .number).frame(width: 72)
                                Text("Lon:").font(.caption)
                                TextField("-74.00", value: $controller.schedule.longitude, format: .number).frame(width: 72)
                                Spacer()
                                Text("Today: Sunrise \(CircadianSchedule.formatClockHour(solar.sunrise)) · Sunset \(CircadianSchedule.formatClockHour(solar.sunset))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack(spacing: 14) {
                            Toggle("Deepen after \(controller.schedule.nightStartHour):\(String(format: "%02d", controller.schedule.nightStartMinute)) (Late Night)", isOn: $controller.schedule.enableLateNightStage)
                            if controller.schedule.enableLateNightStage {
                                Picker("", selection: $controller.schedule.nightPreset) {
                                    Text("Ember").tag(PaperPresetID.ember)
                                    Text("Deep Red").tag(PaperPresetID.deepRed)
                                    Text("Amber").tag(PaperPresetID.amber)
                                }
                                .frame(width: 120)
                            }
                        }
                    }
                }
                .padding(8)
            }

            HStack(alignment: .top, spacing: 12) {
                phaseProfileCard(
                    title: "Daytime Profile",
                    icon: "sun.max",
                    isCurrentlyActive: !controller.isEditingNightProfile,
                    config: $controller.dayConfig,
                    onPreview: { controller.setDayNightMode(.day) }
                )
                phaseProfileCard(
                    title: "Night Shift Profile",
                    icon: "moon.fill",
                    isCurrentlyActive: controller.isEditingNightProfile,
                    config: $controller.nightConfig,
                    onPreview: { controller.setDayNightMode(.night) }
                )
            }

            Divider()

            sectionHeader("Paper Textures (10 Crafted Surfaces)", subtitle: "Pixel-aligned procedural Metal grain rendered once per change — 0% idle GPU.")

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], spacing: 10) {
                ForEach(PaperTextureKind.allCases) { tex in
                    let active = controller.config.activeTextureProfile(isDarkAppearance: controller.displayManager.isDarkAppearance).texture == tex
                    Button {
                        controller.setTexture(tex)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tex.displayName)
                                .font(.system(size: 12.5, weight: .semibold, design: .serif))
                            Text(tex.subtitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(active ? Color.primary.opacity(0.11) : Color.primary.opacity(0.03)))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? Color.primary : Color.primary.opacity(0.12), lineWidth: active ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            // Dual Light / Dark Texture Profiles (Paperman)
            GroupBox("Dual Light / Dark Appearance Profiles") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Use separate textures & opacities for Light and Dark screens", isOn: Binding(
                        get: { controller.config.adaptTextureToAppearance },
                        set: { var c = controller.config; c.adaptTextureToAppearance = $0; controller.config = c }
                    ))

                    HStack(spacing: 14) {
                        Text("Light Mode").frame(width: 82, alignment: .leading)
                        Picker("", selection: Binding(
                            get: { controller.config.lightProfile.texture },
                            set: { controller.setTexture($0, forDarkMode: false) }
                        )) {
                            ForEach(PaperTextureKind.allCases) { Text($0.displayName).tag($0) }
                        }.frame(width: 170)
                        Slider(value: Binding(
                            get: { controller.config.lightProfile.opacity },
                            set: { controller.setTextureOpacity($0, forDarkMode: false) }
                        ), in: 0.0...0.35)
                        Text("\(Int(round(controller.config.lightProfile.opacity * 100)))%")
                            .font(.system(size: 11, design: .monospaced)).frame(width: 38)
                    }

                    HStack(spacing: 14) {
                        Text("Dark Mode").frame(width: 82, alignment: .leading)
                        Picker("", selection: Binding(
                            get: { controller.config.darkProfile.texture },
                            set: { controller.setTexture($0, forDarkMode: true) }
                        )) {
                            ForEach(PaperTextureKind.allCases) { Text($0.displayName).tag($0) }
                        }.frame(width: 170)
                        Slider(value: Binding(
                            get: { controller.config.darkProfile.opacity },
                            set: { controller.setTextureOpacity($0, forDarkMode: true) }
                        ), in: 0.0...0.35)
                        Text("\(Int(round(controller.config.darkProfile.opacity * 100)))%")
                            .font(.system(size: 11, design: .monospaced)).frame(width: 38)
                    }
                }
                .padding(8)
            }

            // Desk Lamp Ambiance
            GroupBox("Desk Lamp Mode") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Ambiance", selection: Binding(
                        get: { controller.config.deskLamp },
                        set: { var c = controller.config; c.deskLamp = $0; controller.config = c }
                    )) {
                        ForEach(DeskLampStyle.allCases) { Text($0.displayName).tag($0) }
                    }
                    HStack {
                        Text("Intensity")
                        Slider(value: Binding(
                            get: { controller.config.deskLampIntensity },
                            set: { var c = controller.config; c.deskLampIntensity = $0; controller.config = c }
                        ), in: 0...1)
                        Text("\(Int(round(controller.config.deskLampIntensity * 100)))%").font(.system(size: 11, design: .monospaced))
                    }
                }
                .padding(8)
            }

            // Flicker-Free & Hardware Optics
            GroupBox("Flicker-Free Dimming & Apple Silicon Optics") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Flicker-Free Mode (keeps built-in backlight at 100% while plugged in, dims in software)", isOn: $controller.flickerFreeEnabled)
                    Toggle("Also keep backlight at 100% on battery power", isOn: $controller.flickerFreeOnBattery)
                        .disabled(!controller.flickerFreeEnabled)
                    Toggle("Disable Temporal Dithering on Apple Silicon displays (IOMobileFramebuffer)", isOn: $controller.disableTemporalDithering)
                    Toggle("Use system Hardware Grayscale (CGDisplayForceToGray) when Saturation is 0%", isOn: $controller.useHardwareGrayscale)
                    HStack {
                        Text("Matte Highlight Softening")
                        Slider(value: Binding(
                            get: { controller.config.matteStrength },
                            set: { var c = controller.config; c.matteStrength = $0; controller.config = c }
                        ), in: 0...1)
                        Text("\(Int(round(controller.config.matteStrength * 100)))%").font(.system(size: 11, design: .monospaced))
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - Tab 2: Focus, Daily Limits, Website Blocker, Wind-Down & Keychain Lock

    private var focusTab: some View {
        let engine = controller.focusEngine
        return VStack(alignment: .leading, spacing: 20) {
            sectionHeader("Focus, Limits & Wind-Down", subtitle: "Honest active screen time (drops idle breaks), multi-browser blocking, and Keychain-locked 10-minute cooldown.")

            // Focus Session
            GroupBox("Focus Session") {
                VStack(alignment: .leading, spacing: 10) {
                    if engine.focusSession.isActive {
                        let mins = max(1, Int(ceil(engine.focusSession.remainingSeconds() / 60)))
                        HStack {
                            Text("Active · \(mins) min remaining \(engine.focusSession.isStrict ? "(Strict)" : "")")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            if engine.focusSession.isStrict && engine.isPasscodeConfigured {
                                SecureField("Passcode", text: $verifyPasscodeInput).frame(width: 110)
                            }
                            Button("End Focus") {
                                if !engine.endFocusSession(passcode: verifyPasscodeInput) {
                                    passcodeFeedback = "Passcode required to end a Strict Focus session."
                                }
                            }
                        }
                    } else {
                        HStack {
                            Picker("Duration", selection: $focusDurationMinutes) {
                                Text("15 min").tag(15)
                                Text("25 min").tag(25)
                                Text("45 min").tag(45)
                                Text("60 min").tag(60)
                                Text("90 min").tag(90)
                            }
                            .frame(width: 160)
                            Toggle("Strict Mode", isOn: $focusStrict)
                            Spacer()
                            Button("Start Focus Session") {
                                engine.startFocusSession(minutes: focusDurationMinutes, strict: focusStrict)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
                .padding(8)
            }

            // Wind-Down
            GroupBox("Nightly Wind-Down (15-min warning)") {
                HStack(spacing: 16) {
                    Toggle("Enable", isOn: Binding(
                        get: { engine.windDown.isEnabled },
                        set: { engine.windDown.isEnabled = $0; engine.saveState() }
                    ))
                    Stepper("Start \(engine.windDown.startHour):\(String(format: "%02d", engine.windDown.startMinute))", value: Binding(
                        get: { engine.windDown.startHour },
                        set: { engine.windDown.startHour = $0; engine.saveState() }
                    ), in: 18...23)
                    Stepper("End \(engine.windDown.endHour):00", value: Binding(
                        get: { engine.windDown.endHour },
                        set: { engine.windDown.endHour = $0; engine.saveState() }
                    ), in: 4...11)
                }
                .padding(8)
            }

            // Daily App Limits
            GroupBox("Daily App Limits & Honest Screen Time") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(engine.appLimits) { rule in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.appName).font(.system(size: 12.5, weight: .medium))
                                let used = engine.minutesUsedToday(for: rule.bundleIdentifier)
                                Text(rule.dailyLimitMinutes > 0 ? "\(used) / \(rule.dailyLimitMinutes) min used today" : "Blocked in Focus / Wind-Down (\(used)m today)")
                                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(rule.alwaysBlocked ? "Always" : "\(rule.dailyLimitMinutes)m/day") {
                                var updated = rule
                                updated.dailyLimitMinutes = rule.dailyLimitMinutes == 0 ? 30 : (rule.dailyLimitMinutes == 30 ? 60 : 0)
                                engine.addOrTightenAppLimit(updated)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("Remove") {
                                if !engine.removeAppLimit(bundleID: rule.bundleIdentifier) {
                                    passcodeFeedback = "Locked. Start the 10-minute cooldown below to loosen rules."
                                }
                            }
                            .disabled(!engine.canLoosenRulesNow)
                            .controlSize(.small)
                        }
                    }

                    Button("+ Add App Limit…") {
                        pickApp { bundleID, name in
                            engine.addOrTightenAppLimit(AppLimitRule(bundleIdentifier: bundleID, appName: name, dailyLimitMinutes: 30))
                        }
                    }
                    .controlSize(.small)
                }
                .padding(8)
            }

            // Blocked Websites
            GroupBox("Blocked Websites (Safari, Chrome, Arc, Brave, Edge, Firefox & Calm Browser)") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("Add domain (e.g. x.com, youtube.com)", text: $newBlockedDomain)
                            .textFieldStyle(.roundedBorder)
                        Button("Add Site") {
                            engine.addBlockedSite(newBlockedDomain, alwaysBlocked: true)
                            newBlockedDomain = ""
                        }
                        .disabled(newBlockedDomain.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    ForEach(engine.blockedSites) { site in
                        HStack {
                            Text(site.normalizedDomain).font(.system(size: 12, design: .monospaced))
                            Spacer()
                            Text(site.alwaysBlocked ? "Always blocked" : "Focus & Wind-Down")
                                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                            Button("Remove") {
                                if !engine.removeBlockedSite(domain: site.normalizedDomain) {
                                    passcodeFeedback = "Locked. Start the 10-minute cooldown below to loosen rules."
                                }
                            }
                            .disabled(!engine.canLoosenRulesNow)
                            .controlSize(.small)
                        }
                    }

                    Divider()
                    HStack {
                        Button(engine.hostsBlockingActive ? "Clear System /etc/hosts Block" : "Sync Always-Blocked Sites to /etc/hosts") {
                            let ok = engine.syncSystemHostsBlock(enable: !engine.hostsBlockingActive)
                            hostsStatusNote = ok ? "Updated /etc/hosts cleanly." : "Cancelled or not authorized."
                        }
                        .controlSize(.small)
                        if !hostsStatusNote.isEmpty {
                            Text(hostsStatusNote).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(8)
            }

            // Keychain Passcode & 10-Minute Cooldown
            GroupBox("Hard-to-Undo Lock (macOS Keychain + 10-Minute Wait)") {
                VStack(alignment: .leading, spacing: 10) {
                    if !engine.isPasscodeConfigured {
                        HStack {
                            SecureField("Set 4+ digit passcode", text: $newPasscode).frame(width: 180)
                            Button("Lock Rules in Keychain") {
                                if engine.configurePasscode(newPasscode) {
                                    newPasscode = ""
                                    passcodeFeedback = "Passcode saved in macOS Keychain."
                                } else {
                                    passcodeFeedback = "Enter at least 4 characters."
                                }
                            }
                        }
                    } else {
                        if engine.cooldownRemainingSeconds > 0 {
                            let mins = Int(engine.cooldownRemainingSeconds) / 60
                            let secs = Int(engine.cooldownRemainingSeconds) % 60
                            Text(String(format: "Unlocks in %d:%02d — wait before loosening rules.", mins, secs))
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        } else if engine.isUnlockedForLoosening {
                            HStack {
                                Text("Rules unlocked for editing.").foregroundStyle(.secondary)
                                Button("Re-Lock Now") { engine.lockRulesImmediately() }
                            }
                        } else {
                            HStack {
                                Button("Start 10-Minute Cooldown") {
                                    engine.startTenMinuteCooldown()
                                }
                                SecureField("Passcode (after wait)", text: $verifyPasscodeInput).frame(width: 150)
                                Button("Unlock") {
                                    if engine.verifyAndUnlockLoosening(passcode: verifyPasscodeInput) {
                                        passcodeFeedback = "Unlocked for 15 minutes."
                                        verifyPasscodeInput = ""
                                    } else {
                                        passcodeFeedback = "Wait for cooldown to finish and verify passcode."
                                    }
                                }
                            }
                        }
                    }

                    Toggle("Lock Terminal & Activity Monitor during Strict Focus / Wind-Down", isOn: Binding(
                        get: { engine.lockTerminalAndActivityMonitor },
                        set: { engine.lockTerminalAndActivityMonitor = $0; engine.saveState() }
                    ))
                    Toggle("Auto-reopen via LaunchAgent if force-quit during limits", isOn: Binding(
                        get: { engine.watchdogEnabled },
                        set: { engine.setWatchdogEnabled($0) }
                    ))

                    if !passcodeFeedback.isEmpty {
                        Text(passcodeFeedback).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - Tab 3: Apps & Displays

    private var appsAndDisplaysTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("App Rules & Multi-Monitor Setup", subtitle: "Automatically step aside for color-critical apps, or run only inside reading & writing apps.")

            GroupBox("Per-App Paper Behavior") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Rule Mode", selection: Binding(
                        get: { controller.appRuleMonitor.mode },
                        set: { controller.appRuleMonitor.mode = $0; controller.appRuleMonitor.evaluate() }
                    )) {
                        Text("Pause in listed apps (Exclude)").tag(AppRuleMode.excludeListed)
                        Text("Only run in listed apps (Allowlist)").tag(AppRuleMode.allowOnlyListed)
                    }
                    .pickerStyle(.segmented)

                    let list = controller.appRuleMonitor.mode == .excludeListed
                        ? controller.appRuleMonitor.excludedApps
                        : controller.appRuleMonitor.allowedApps

                    ForEach(list) { entry in
                        HStack {
                            Text(entry.displayName)
                            Spacer()
                            Text(entry.bundleIdentifier).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                            Button("Remove") {
                                if controller.appRuleMonitor.mode == .excludeListed {
                                    controller.appRuleMonitor.excludedApps.removeAll { $0.bundleIdentifier == entry.bundleIdentifier }
                                } else {
                                    controller.appRuleMonitor.allowedApps.removeAll { $0.bundleIdentifier == entry.bundleIdentifier }
                                }
                                controller.appRuleMonitor.evaluate()
                            }
                            .controlSize(.small)
                        }
                    }

                    Button("+ Add Application…") {
                        pickApp { bundleID, name in
                            let item = AppRuleEntry(bundleIdentifier: bundleID, displayName: name)
                            if controller.appRuleMonitor.mode == .excludeListed {
                                if !controller.appRuleMonitor.excludedApps.contains(item) {
                                    controller.appRuleMonitor.excludedApps.append(item)
                                }
                            } else {
                                if !controller.appRuleMonitor.allowedApps.contains(item) {
                                    controller.appRuleMonitor.allowedApps.append(item)
                                }
                            }
                            controller.appRuleMonitor.evaluate()
                        }
                    }
                    .controlSize(.small)
                }
                .padding(8)
            }

            GroupBox("Connected Displays — Independent Per-Monitor Calibration") {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Tune Brightness, White Cap, Black Floor, Saturation, Warmth, Texture, and Desk Lamp independently for each connected display. Overrides persist by monitor hardware identity across unplugs and reboots.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    ForEach(controller.displayManager.displays) { d in
                        displayCalibrationCard(for: d)
                    }

                    Divider()
                    Toggle("Automatically pause Overcast when running on battery", isOn: $controller.pauseOnBattery)
                }
                .padding(8)
            }
        }
    }

    private func displayCalibrationCard(for d: DisplayDescriptor) -> some View {
        let cfg = controller.effectiveConfig(for: d)
        let isCustom = controller.hasCustomOverride(for: d.stableKey)
        let enabled = controller.isDisplayEnabled(d)
        let profile = cfg.activeTextureProfile(isDarkAppearance: controller.displayManager.isDarkAppearance)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle(isOn: Binding(
                    get: { enabled },
                    set: { _ in controller.toggleDisplay(d) }
                )) {
                    HStack(spacing: 6) {
                        Text(d.name)
                            .font(.system(size: 13, weight: .semibold))
                        Text("\(d.resolutionText)\(d.isBuiltIn ? " · Built-in" : " · External")")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(isCustom ? "Custom" : "Synced")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(isCustom ? Color.primary : Color.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(isCustom ? 0.12 : 0.05))
                            .cornerRadius(4)
                    }
                }
                .toggleStyle(.checkbox)

                Spacer()

                if isCustom {
                    Button("Reset") {
                        controller.resetDisplayOverride(forKey: d.stableKey)
                    }
                    .controlSize(.small)
                }
                Button("Copy to All") {
                    controller.syncAllDisplays(to: d.stableKey)
                }
                .controlSize(.small)
            }

            if enabled {
                HStack(spacing: 12) {
                    Picker("Mode", selection: Binding(
                        get: { cfg.presetID },
                        set: { controller.selectPreset($0, forKey: d.stableKey, useSelectedScope: false) }
                    )) {
                        ForEach(PaperPresetID.shippedPresets) { Text($0.displayName).tag($0) }
                        if cfg.presetID == .custom { Text("Custom").tag(PaperPresetID.custom) }
                    }
                    .frame(width: 155)
                    .controlSize(.small)

                    Picker("Texture", selection: Binding(
                        get: { profile.texture },
                        set: { controller.setTexture($0, forKey: d.stableKey, useSelectedScope: false) }
                    )) {
                        ForEach(PaperTextureKind.allCases) { Text($0.displayName).tag($0) }
                    }
                    .frame(width: 195)
                    .controlSize(.small)

                    Picker("Lamp", selection: Binding(
                        get: { cfg.deskLamp },
                        set: { lamp in
                            controller.updateConfig(forKey: d.stableKey) {
                                $0.deskLamp = lamp
                                if lamp != .off && $0.deskLampIntensity < 0.1 { $0.deskLampIntensity = 0.45 }
                            }
                        }
                    )) {
                        ForEach(DeskLampStyle.allCases) { Text($0.displayName).tag($0) }
                    }
                    .frame(width: 170)
                    .controlSize(.small)
                }

                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        compactDisplaySlider(
                            label: "Brightness",
                            valueText: "\(Int(round(cfg.softwareBrightness * 100)))%",
                            value: Binding(
                                get: { cfg.softwareBrightness },
                                set: { val in controller.updateConfig(forKey: d.stableKey) { $0.softwareBrightness = val } }
                            ),
                            range: 0.15...1.0
                        )
                        compactDisplaySlider(
                            label: "White Cap",
                            valueText: "\(Int(round(cfg.whiteCap * 100)))%",
                            value: Binding(
                                get: { cfg.whiteCap },
                                set: { val in controller.updateConfig(forKey: d.stableKey) { $0.whiteCap = val; $0.presetID = .custom } }
                            ),
                            range: 0.35...1.0
                        )
                    }
                    GridRow {
                        compactDisplaySlider(
                            label: "Saturation",
                            valueText: "\(Int(round(cfg.saturation * 100)))%",
                            value: Binding(
                                get: { cfg.saturation },
                                set: { val in controller.updateConfig(forKey: d.stableKey) { $0.saturation = val; $0.presetID = .custom } }
                            ),
                            range: 0.0...1.0
                        )
                        compactDisplaySlider(
                            label: "Warmth",
                            valueText: cfg.redOnlyMode ? "Red" : "\(Int(cfg.warmthKelvin))K",
                            value: Binding(
                                get: { cfg.warmthKelvin },
                                set: { val in controller.updateConfig(forKey: d.stableKey) { $0.warmthKelvin = val; $0.redOnlyMode = false; $0.presetID = .custom } }
                            ),
                            range: 1800...6500
                        )
                    }
                    GridRow {
                        compactDisplaySlider(
                            label: "Black Floor",
                            valueText: "\(Int(round(cfg.blackFloor * 100)))%",
                            value: Binding(
                                get: { cfg.blackFloor },
                                set: { val in controller.updateConfig(forKey: d.stableKey) { $0.blackFloor = val; $0.presetID = .custom } }
                            ),
                            range: 0.0...0.14
                        )
                        compactDisplaySlider(
                            label: "Grain",
                            valueText: "\(Int(round(profile.opacity * 100)))%",
                            value: Binding(
                                get: { profile.opacity },
                                set: { val in controller.setTextureOpacity(val, forKey: d.stableKey, useSelectedScope: false) }
                            ),
                            range: 0.0...0.35
                        )
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.11), lineWidth: 1))
    }

    private func compactDisplaySlider(label: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 66, alignment: .leading)
            Slider(value: value, in: range)
                .controlSize(.small)
            Text(valueText)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
        }
    }

    // MARK: - Tab 4: Art Mode

    private var artModeTab: some View {
        let art = controller.artModeController
        return VStack(alignment: .leading, spacing: 20) {
            sectionHeader("Art Mode (Framed Gallery on Idle)", subtitle: "Step away and your screen becomes a framed painting with mat and matching paper texture.")

            HStack {
                Toggle("Activate Art Mode on idle", isOn: Binding(
                    get: { art.isIdleTriggerEnabled },
                    set: { art.isIdleTriggerEnabled = $0 }
                ))
                Picker("After", selection: Binding(
                    get: { art.idleTimeoutMinutes },
                    set: { art.idleTimeoutMinutes = $0 }
                )) {
                    Text("2 min").tag(2)
                    Text("5 min").tag(5)
                    Text("10 min").tag(10)
                    Text("15 min").tag(15)
                    Text("30 min").tag(30)
                }
                .frame(width: 110)

                Spacer()

                Button("Preview Art Mode") {
                    art.presentNow()
                }
                .buttonStyle(.borderedProminent)

                Button("Open Gallery Folder") {
                    NSWorkspace.shared.open(controller.libraryStore.galleryDir)
                }
            }

            Picker("Style", selection: Binding(
                get: { art.selectedStyle },
                set: { art.selectedStyle = $0 }
            )) {
                ForEach(ArtStyle.allCases) { style in
                    Text(style.displayName).tag(style)
                }
            }
            .pickerStyle(.segmented)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                ForEach(ArtworkPiece.pieces(for: art.selectedStyle)) { piece in
                    let isSelected = art.selectedPieceID == piece.id
                    Button {
                        art.selectedPieceID = piece.id
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 4) {
                                swatch(piece.palettePrimary)
                                swatch(piece.paletteSecondary)
                                swatch(piece.paletteAccent)
                                Spacer()
                                Text(piece.frameTone.capitalized)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Text(piece.title)
                                .font(.system(size: 13, weight: .semibold, design: .serif))
                                .lineLimit(2)
                            Text(piece.subtitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? Color.primary.opacity(0.1) : Color.primary.opacity(0.03)))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.primary : Color.primary.opacity(0.12), lineWidth: isSelected ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tab 5: Shortcuts, System & iOS Companion

    private var systemTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("Shortcuts, System & Companion", subtitle: "100% local, zero telemetry, zero Screen Recording permission, crash-safe display restore.")

            GroupBox("Global Keyboard Shortcuts") {
                VStack(alignment: .leading, spacing: 6) {
                    shortcutRow("⌘⇧P", "Toggle Overcast paper display on / off")
                    shortcutRow("⌘⇧N", "Switch between Daytime & Night Shift profiles")
                    shortcutRow("⌃⌥⌘⎋", "Quick True-Color Peek (instant bypass & return)")
                    shortcutRow("⌘⇧H", "Toggle Paper Home Mode (Paper Computer <-> Desktop Lite)")
                    shortcutRow("⌘⇧A", "Launch Art Mode framed gallery")
                    shortcutRow("⌃⌥⌘[ / ⌃⌥⌘]", "Flicker-Free Software Brightness Down / Up")
                    Divider()
                    shortcutRow("⌃↑", "Paper Home: Recents card switcher")
                    shortcutRow("⌃↓", "Paper Home: Go Home")
                    shortcutRow("⌃← / ⌃→", "Paper Home: Switch between open apps")
                    shortcutRow("⌥Click", "Paper Home: Open second app in Split Screen")
                    shortcutRow("⌘Space", "Paper Home: Universal Search (Apps, Notes, Books, Highlights)")
                }
                .padding(8)
            }

            GroupBox("Startup & Files") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Launch Overcast at login", isOn: Binding(
                        get: { controller.launchAtLogin },
                        set: { controller.setLaunchAtLogin($0) }
                    ))
                    HStack {
                        Button("Open ~/Documents/Overcast in Finder") {
                            NSWorkspace.shared.open(controller.libraryStore.rootDir)
                        }
                        Spacer()
                        Button("Emergency Restore All Displays") {
                            controller.isEnabled = false
                            controller.gammaController.restoreAll()
                            controller.overlayController.hideAll()
                        }
                    }
                }
                .padding(8)
            }

            GroupBox("iPhone Companion & Safari Extension") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Overcast shares its optical presets and Metal shaders with the Overcast iPhone app and Safari extension (for both iOS Safari and macOS Safari) in this repository.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text("Open FlatpageiOS/OvercastiOS.xcodeproj in Xcode to deploy the native EPUB/PDF/Markdown reader, Safari paper filter extension, and iOS Shortcuts Reduce White Point pack directly to your iPhone.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .padding(8)
            }
        }
    }

    // MARK: - Helpers

    private func phaseProfileCard(
        title: String,
        icon: String,
        isCurrentlyActive: Bool,
        config: Binding<OpticalConfig>,
        onPreview: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.system(size: 13, weight: .semibold, design: .serif))
                Spacer()
                if isCurrentlyActive {
                    Text("Active")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.primary.opacity(0.12))
                        .cornerRadius(4)
                } else {
                    Button("Preview") { onPreview() }
                        .controlSize(.small)
                }
            }

            Picker("Preset", selection: Binding(
                get: { config.wrappedValue.presetID },
                set: { newPreset in
                    var next = OpticalConfig.preset(newPreset)
                    next.softwareBrightness = config.wrappedValue.softwareBrightness
                    next.deskLamp = config.wrappedValue.deskLamp
                    next.deskLampIntensity = config.wrappedValue.deskLampIntensity
                    config.wrappedValue = next
                }
            )) {
                ForEach(PaperPresetID.shippedPresets) { Text($0.displayName).tag($0) }
                if config.wrappedValue.presetID == .custom { Text("Custom").tag(PaperPresetID.custom) }
            }
            .controlSize(.small)

            compactDisplaySlider(
                label: "Warmth",
                valueText: config.wrappedValue.redOnlyMode ? "Red" : "\(Int(config.wrappedValue.warmthKelvin))K",
                value: Binding(
                    get: { config.wrappedValue.warmthKelvin },
                    set: { config.wrappedValue.warmthKelvin = $0; config.wrappedValue.redOnlyMode = false; config.wrappedValue.presetID = .custom }
                ),
                range: 1800...6500
            )
            compactDisplaySlider(
                label: "White Cap",
                valueText: "\(Int(round(config.wrappedValue.whiteCap * 100)))%",
                value: Binding(
                    get: { config.wrappedValue.whiteCap },
                    set: { config.wrappedValue.whiteCap = $0; config.wrappedValue.presetID = .custom }
                ),
                range: 0.35...1.0
            )
            compactDisplaySlider(
                label: "Saturation",
                valueText: "\(Int(round(config.wrappedValue.saturation * 100)))%",
                value: Binding(
                    get: { config.wrappedValue.saturation },
                    set: { config.wrappedValue.saturation = $0; config.wrappedValue.presetID = .custom }
                ),
                range: 0.0...1.0
            )
            compactDisplaySlider(
                label: "Brightness",
                valueText: "\(Int(round(config.wrappedValue.softwareBrightness * 100)))%",
                value: Binding(
                    get: { config.wrappedValue.softwareBrightness },
                    set: { config.wrappedValue.softwareBrightness = $0 }
                ),
                range: 0.15...1.0
            )
            Picker("Desk Lamp", selection: Binding(
                get: { config.wrappedValue.deskLamp },
                set: {
                    config.wrappedValue.deskLamp = $0
                    if $0 != .off && config.wrappedValue.deskLampIntensity < 0.1 {
                        config.wrappedValue.deskLampIntensity = 0.45
                    }
                }
            )) {
                ForEach(DeskLampStyle.allCases) { Text($0.displayName).tag($0) }
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(isCurrentlyActive ? 0.06 : 0.025)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(isCurrentlyActive ? 0.32 : 0.11), lineWidth: 1))
    }

    private func sectionHeader(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 18, weight: .semibold, design: .serif))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .frame(width: 115, alignment: .leading)
            Text(desc).font(.system(size: 12))
            Spacer()
        }
    }

    private func swatch(_ rgb: [Float]) -> some View {
        let r = Double(rgb.indices.contains(0) ? rgb[0] : 0.5)
        let g = Double(rgb.indices.contains(1) ? rgb[1] : 0.5)
        let b = Double(rgb.indices.contains(2) ? rgb[2] : 0.5)
        return Circle().fill(Color(red: r, green: g, blue: b)).frame(width: 12, height: 12)
    }

    private func pickApp(completion: @escaping (String, String) -> Void) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url), let bid = bundle.bundleIdentifier {
            let name = url.deletingPathExtension().lastPathComponent
            completion(bid, name)
        }
    }
}
