import AppKit
import FlatpageCore
import SwiftUI

/// Compact, calm monochrome MenuBarExtra popover (~344pt wide) with full independent per-display tuning.
public struct MenuBarPopoverView: View {
    @ObservedObject var controller: FlatpageController

    public init(controller: FlatpageController) {
        self.controller = controller
    }

    private var editingConfig: OpticalConfig {
        controller.activeEditingConfig
    }

    private var activeProfile: AppearanceTextureProfile {
        editingConfig.activeTextureProfile(isDarkAppearance: controller.displayManager.isDarkAppearance)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            headerSection
            dayNightShiftBar
            if controller.displayManager.displays.count > 1 {
                displayScopeStrip
            }
            Divider()
            presetsSection
            Divider()
            opticalSlidersSection
            Divider()
            textureAndLampSection
            Divider()
            quickActionsRow
            Divider()
            displaysAndContextSection
            Divider()
            footerSection
        }
        .padding(14)
        .frame(width: 348)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Overcast")
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                    Text(controller.activeStatusSummary)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07))
                        .cornerRadius(4)
                }
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { controller.isEnabled },
                set: { val in
                    controller.isEnabled = val
                    if val { controller.isTrueColorPeek = false; controller.cancelSnooze() }
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
        }
    }

    // MARK: - Daytime & Night Shift Bar (1-Click Day | Night | Auto)

    private var dayNightShiftBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                dayNightPill(mode: .day, icon: "sun.max", label: "Day")
                dayNightPill(mode: .night, icon: "moon.fill", label: "Night")
                dayNightPill(mode: .automatic, icon: "sun.horizon", label: "Auto")
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))

            Spacer()

            Button {
                controller.openSettingsWindow(initialTab: .display)
            } label: {
                Text(controller.nightShiftStatusText)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .help("Configure Daytime & Night Shift schedule (⌘⇧N toggles Day/Night)")
        }
    }

    private func dayNightPill(mode: DayNightMode, icon: String, label: String) -> some View {
        let selected = controller.schedule.mode == mode
        return Button {
            controller.setDayNightMode(mode)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 9.5))
                Text(label)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(selected ? Color.primary : Color.clear)
            )
            .foregroundStyle(selected ? Color(nsColor: .windowBackgroundColor) : Color.primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Per-Display Target Strip (All | Built-in | External 1 | External 2...)

    private var displayScopeStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    scopePill(title: "All", isSelected: controller.selectedDisplayScope == nil, hasOverride: false, isDisabled: false) {
                        controller.selectedDisplayScope = nil
                        HotkeyAndBrightnessController.performHapticClick()
                    }
                    ForEach(controller.displayManager.displays) { d in
                        scopePill(
                            title: d.shortName,
                            isSelected: controller.selectedDisplayScope == d.stableKey,
                            hasOverride: controller.hasCustomOverride(for: d.stableKey),
                            isDisabled: !controller.isDisplayEnabled(d)
                        ) {
                            controller.selectedDisplayScope = d.stableKey
                            HotkeyAndBrightnessController.performHapticClick()
                        }
                    }
                }
            }

            if let selected = controller.selectedDisplayDescriptor {
                HStack(spacing: 8) {
                    Toggle(isOn: Binding(
                        get: { controller.isDisplayEnabled(selected) },
                        set: { _ in controller.toggleDisplay(selected) }
                    )) {
                        Text("\(selected.name) · \(selected.resolutionText)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .toggleStyle(.checkbox)
                    .controlSize(.small)

                    Spacer()

                    if controller.hasCustomOverride(for: selected.stableKey) {
                        Button("Reset") {
                            controller.resetDisplayOverride(forKey: selected.stableKey)
                        }
                        .font(.system(size: 10.5))
                        .buttonStyle(.link)
                    }

                    Button("Sync All") {
                        controller.syncAllDisplays(to: selected.stableKey)
                    }
                    .font(.system(size: 10.5))
                    .buttonStyle(.link)
                }
            } else if !controller.displayOverrides.isEmpty {
                HStack {
                    Text("\(controller.displayOverrides.count) display(s) have custom overrides")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Sync All") {
                        controller.syncAllDisplays(to: nil)
                    }
                    .font(.system(size: 10.5))
                    .buttonStyle(.link)
                }
            }
        }
    }

    private func scopePill(title: String, isSelected: Bool, hasOverride: Bool, isDisabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if isDisabled {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 9))
                }
                Text(title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                if hasOverride {
                    Circle()
                        .fill(isSelected ? Color(nsColor: .windowBackgroundColor) : Color.primary)
                        .frame(width: 4, height: 4)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? Color.primary : Color.primary.opacity(0.06))
            )
            .foregroundStyle(isSelected ? Color(nsColor: .windowBackgroundColor) : (isDisabled ? Color.secondary : Color.primary))
            .opacity(isDisabled && !isSelected ? 0.65 : 1.0)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 7 Presets (Paper, Warm, Colorsoft, Sunset, Amber, Ember, Red)

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 5) {
                ForEach(PaperPresetID.shippedPresets) { preset in
                    let selected = controller.isEnabled && editingConfig.presetID == preset
                    Button {
                        controller.selectPreset(preset)
                    } label: {
                        Text(preset.displayName)
                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(selected ? Color.primary : Color.primary.opacity(0.06))
                            )
                            .foregroundStyle(selected ? Color(nsColor: .windowBackgroundColor) : Color.primary)
                    }
                    .buttonStyle(.plain)
                }

                // 8th slot: True Color Peek quick button
                Button {
                    controller.toggleTrueColorPeek()
                } label: {
                    Text(controller.isTrueColorPeek ? "Resume" : "Peek")
                        .font(.system(size: 11, weight: controller.isTrueColorPeek ? .semibold : .regular))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.primary.opacity(controller.isTrueColorPeek ? 0.8 : 0.22), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help("Quick True-Color Peek (⌃⌥⌘⎋)")
            }
        }
    }

    // MARK: - Core Optical Sliders (Bound to Selected Display or All Displays)

    private var opticalSlidersSection: some View {
        VStack(spacing: 8) {
            sliderRow(
                label: "White Cap",
                valueText: "\(Int(round(editingConfig.whiteCap * 100)))%",
                value: Binding(
                    get: { editingConfig.whiteCap },
                    set: { val in
                        controller.updateConfig(forKey: controller.selectedDisplayScope) {
                            $0.whiteCap = val
                            $0.presetID = .custom
                        }
                    }
                ),
                range: 0.35...1.0
            )

            sliderRow(
                label: "Black Floor",
                valueText: "\(Int(round(editingConfig.blackFloor * 100)))%",
                value: Binding(
                    get: { editingConfig.blackFloor },
                    set: { val in
                        controller.updateConfig(forKey: controller.selectedDisplayScope) {
                            $0.blackFloor = val
                            $0.presetID = .custom
                        }
                    }
                ),
                range: 0.0...0.14
            )

            sliderRow(
                label: "Saturation",
                valueText: "\(Int(round(editingConfig.saturation * 100)))%",
                value: Binding(
                    get: { editingConfig.saturation },
                    set: { val in
                        controller.updateConfig(forKey: controller.selectedDisplayScope) {
                            $0.saturation = val
                            $0.presetID = .custom
                        }
                    }
                ),
                range: 0.0...1.0
            )

            sliderRow(
                label: "Warmth",
                valueText: editingConfig.redOnlyMode ? "Red" : "\(Int(editingConfig.warmthKelvin))K",
                value: Binding(
                    get: { editingConfig.warmthKelvin },
                    set: { val in
                        controller.updateConfig(forKey: controller.selectedDisplayScope) {
                            $0.warmthKelvin = val
                            $0.redOnlyMode = false
                            $0.presetID = .custom
                        }
                    }
                ),
                range: 1800...6500
            )

            HStack(spacing: 8) {
                Button {
                    controller.flickerFreeEnabled.toggle()
                } label: {
                    Image(systemName: controller.flickerFreeEnabled ? "waveform.path.ecg.rectangle.fill" : "sun.min")
                        .font(.system(size: 11))
                        .foregroundStyle(controller.flickerFreeEnabled ? Color.primary : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("Flicker-Free Mode: keeps backlight at 100% and dims in software")

                Text("Brightness")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(width: 62, alignment: .leading)

                Slider(
                    value: Binding(
                        get: { editingConfig.softwareBrightness },
                        set: { val in
                            controller.updateConfig(forKey: controller.selectedDisplayScope) {
                                $0.softwareBrightness = val
                            }
                        }
                    ),
                    in: 0.15...1.0
                )
                .controlSize(.small)

                Text("\(Int(round(editingConfig.softwareBrightness * 100)))%")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }
        }
    }

    // MARK: - Paper Texture (10) & Desk Lamp (6)

    private var textureAndLampSection: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Texture")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                if editingConfig.adaptTextureToAppearance {
                    Text(controller.displayManager.isDarkAppearance ? "Dark" : "Light")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Color.primary.opacity(0.07))
                        .cornerRadius(3)
                }
                Spacer()
                Picker("", selection: Binding(
                    get: { activeProfile.texture },
                    set: { controller.setTexture($0) }
                )) {
                    ForEach(PaperTextureKind.allCases) { tex in
                        Text(tex.displayName).tag(tex)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 160)
            }

            sliderRow(
                label: "Grain",
                valueText: "\(Int(round(activeProfile.opacity * 100)))%",
                value: Binding(
                    get: { activeProfile.opacity },
                    set: { controller.setTextureOpacity($0) }
                ),
                range: 0.0...0.35
            )

            HStack {
                Text("Desk Lamp")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: Binding(
                    get: { editingConfig.deskLamp },
                    set: { lamp in
                        controller.updateConfig(forKey: controller.selectedDisplayScope) {
                            $0.deskLamp = lamp
                            if lamp != .off && $0.deskLampIntensity < 0.1 { $0.deskLampIntensity = 0.45 }
                        }
                    }
                )) {
                    ForEach(DeskLampStyle.allCases) { lamp in
                        Text(lamp.displayName).tag(lamp)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 160)
            }

            if editingConfig.deskLamp != .off {
                sliderRow(
                    label: "Lamp Glow",
                    valueText: "\(Int(round(editingConfig.deskLampIntensity * 100)))%",
                    value: Binding(
                        get: { editingConfig.deskLampIntensity },
                        set: { val in
                            controller.updateConfig(forKey: controller.selectedDisplayScope) {
                                $0.deskLampIntensity = val
                            }
                        }
                    ),
                    range: 0.0...1.0
                )
            }
        }
    }

    // MARK: - Quick Mode & Utility Actions

    private var quickActionsRow: some View {
        HStack(spacing: 6) {
            Button {
                controller.togglePaperHome()
            } label: {
                Label(controller.isPaperHomeOpen ? "Desktop" : "Paper Home", systemImage: "rectangle.inset.filled")
                    .font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Toggle full-screen Paper Home shell (⌘⇧H)")

            Button {
                controller.artModeController.presentNow()
            } label: {
                Label("Art Mode", systemImage: "photo.artframe")
                    .font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Launch Framed Painting Gallery (⌘⇧A)")

            Menu {
                if controller.isSnoozedNow {
                    Button("Resume Now") { controller.cancelSnooze() }
                } else {
                    Button("Snooze 5 min") { controller.snooze(minutes: 5) }
                    Button("Snooze 15 min") { controller.snooze(minutes: 15) }
                    Button("Snooze 30 min") { controller.snooze(minutes: 30) }
                    Button("Snooze 1 hour") { controller.snooze(minutes: 60) }
                }
            } label: {
                Label(controller.isSnoozedNow ? "Resume" : "Snooze", systemImage: "moon.zzz")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    // MARK: - Displays, App Rule & Focus Quick Row

    private var displaysAndContextSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !controller.displayManager.displays.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("DISPLAYS")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Tune All…") {
                            controller.openSettingsWindow(initialTab: .apps)
                        }
                        .font(.system(size: 10))
                        .buttonStyle(.link)
                    }
                    ForEach(controller.displayManager.displays) { d in
                        let cfg = controller.effectiveConfig(for: d)
                        HStack(spacing: 6) {
                            Toggle(isOn: Binding(
                                get: { controller.isDisplayEnabled(d) },
                                set: { _ in controller.toggleDisplay(d) }
                            )) {
                                HStack(spacing: 5) {
                                    Text(d.name)
                                        .font(.system(size: 11.5))
                                        .lineLimit(1)
                                    if controller.hasCustomOverride(for: d.stableKey) {
                                        Text("\(Int(round(cfg.softwareBrightness * 100)))%")
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(Color.primary.opacity(0.07))
                                            .cornerRadius(3)
                                    }
                                }
                            }
                            .toggleStyle(.checkbox)
                            .controlSize(.small)

                            Spacer()

                            Button {
                                controller.selectedDisplayScope = (controller.selectedDisplayScope == d.stableKey) ? nil : d.stableKey
                                HotkeyAndBrightnessController.performHapticClick()
                            } label: {
                                Image(systemName: controller.selectedDisplayScope == d.stableKey ? "slider.horizontal.3" : "slider.horizontal.below.rectangle")
                                    .font(.system(size: 11))
                                    .foregroundStyle(controller.selectedDisplayScope == d.stableKey ? Color.primary : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Adjust \(d.name) independently")
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                if !controller.appRuleMonitor.frontmostAppName.isEmpty {
                    let listed = controller.appRuleMonitor.isCurrentAppInActiveList()
                    Button {
                        controller.appRuleMonitor.toggleCurrentAppRule()
                    } label: {
                        Text(listed ? "Resume for \(controller.appRuleMonitor.frontmostAppName)" : "Pause for \(controller.appRuleMonitor.frontmostAppName)")
                            .font(.system(size: 11))
                            .lineLimit(1)
                    }
                    .buttonStyle(.link)
                }

                Spacer()

                if controller.focusEngine.focusSession.isActive {
                    let mins = max(1, Int(ceil(controller.focusEngine.focusSession.remainingSeconds() / 60)))
                    Button("Focus \(mins)m") {
                        controller.openSettingsWindow(initialTab: .focus)
                    }
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .buttonStyle(.plain)
                } else {
                    Button("25m Focus") {
                        controller.focusEngine.startFocusSession(minutes: 25, strict: false)
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.link)
                }
            }
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            Button("Settings…") {
                controller.openSettingsWindow(initialTab: .display)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .medium))

            Spacer()

            Text("⌘⇧P")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)

            Spacer()

            Button("Quit") {
                controller.shutdownCleanly()
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
        }
    }

    private func sliderRow(label: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Slider(value: value, in: range)
                .controlSize(.small)
            Text(valueText)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
        }
    }
}
