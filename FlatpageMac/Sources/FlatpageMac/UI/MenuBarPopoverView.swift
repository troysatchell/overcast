import AppKit
import FlatpageCore
import SwiftUI

/// Compact, calm monochrome MenuBarExtra popover (~332pt wide).
public struct MenuBarPopoverView: View {
    @ObservedObject var controller: FlatpageController

    public init(controller: FlatpageController) {
        self.controller = controller
    }

    private var activeProfile: AppearanceTextureProfile {
        controller.config.activeTextureProfile(isDarkAppearance: controller.displayManager.isDarkAppearance)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection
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
        .frame(width: 336)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Flatpage")
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                    Text(controller.activeStatusSummary)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07))
                        .cornerRadius(4)
                }
                if controller.schedule.isEnabled {
                    Text("Schedule · \(controller.schedule.currentPeriod().displayName)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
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

    // MARK: - 7 Presets (Paper, Warm, Colorsoft, Sunset, Amber, Ember, Red)

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 5) {
                ForEach(PaperPresetID.shippedPresets) { preset in
                    let selected = controller.isEnabled && controller.config.presetID == preset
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

    // MARK: - Core Optical Sliders

    private var opticalSlidersSection: some View {
        VStack(spacing: 8) {
            sliderRow(
                label: "White Cap",
                valueText: "\(Int(round(controller.config.whiteCap * 100)))%",
                value: Binding(
                    get: { controller.config.whiteCap },
                    set: {
                        var next = controller.config
                        next.whiteCap = $0
                        next.presetID = .custom
                        controller.config = next
                    }
                ),
                range: 0.35...1.0
            )

            sliderRow(
                label: "Black Floor",
                valueText: "\(Int(round(controller.config.blackFloor * 100)))%",
                value: Binding(
                    get: { controller.config.blackFloor },
                    set: {
                        var next = controller.config
                        next.blackFloor = $0
                        next.presetID = .custom
                        controller.config = next
                    }
                ),
                range: 0.0...0.14
            )

            sliderRow(
                label: "Saturation",
                valueText: "\(Int(round(controller.config.saturation * 100)))%",
                value: Binding(
                    get: { controller.config.saturation },
                    set: {
                        var next = controller.config
                        next.saturation = $0
                        next.presetID = .custom
                        controller.config = next
                    }
                ),
                range: 0.0...1.0
            )

            sliderRow(
                label: "Warmth",
                valueText: controller.config.redOnlyMode ? "Red" : "\(Int(controller.config.warmthKelvin))K",
                value: Binding(
                    get: { controller.config.warmthKelvin },
                    set: {
                        var next = controller.config
                        next.warmthKelvin = $0
                        next.redOnlyMode = false
                        next.presetID = .custom
                        controller.config = next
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
                        get: { controller.config.softwareBrightness },
                        set: {
                            var next = controller.config
                            next.softwareBrightness = $0
                            controller.config = next
                        }
                    ),
                    in: 0.15...1.0
                )
                .controlSize(.small)

                Text("\(Int(round(controller.config.softwareBrightness * 100)))%")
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
                if controller.config.adaptTextureToAppearance {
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
                .frame(width: 158)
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
                    get: { controller.config.deskLamp },
                    set: {
                        var next = controller.config
                        next.deskLamp = $0
                        if $0 != .off && next.deskLampIntensity < 0.1 { next.deskLampIntensity = 0.45 }
                        controller.config = next
                    }
                )) {
                    ForEach(DeskLampStyle.allCases) { lamp in
                        Text(lamp.displayName).tag(lamp)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 158)
            }

            if controller.config.deskLamp != .off {
                sliderRow(
                    label: "Lamp Glow",
                    valueText: "\(Int(round(controller.config.deskLampIntensity * 100)))%",
                    value: Binding(
                        get: { controller.config.deskLampIntensity },
                        set: {
                            var next = controller.config
                            next.deskLampIntensity = $0
                            controller.config = next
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
                    Text("DISPLAYS")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    ForEach(controller.displayManager.displays) { d in
                        Toggle(isOn: Binding(
                            get: { controller.isDisplayEnabled(d.id) },
                            set: { _ in controller.toggleDisplay(d.id) }
                        )) {
                            HStack {
                                Text(d.name)
                                    .font(.system(size: 11.5))
                                    .lineLimit(1)
                                Spacer()
                                Text(d.resolutionText)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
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
