import FlatpageCore
import SwiftUI

public struct IOSSettingsAndShortcutsView: View {
    @ObservedObject var store: IOSLibraryStore
    @Environment(\.openURL) private var openURL
    @State private var copiedRecipe = false

    private let shortcutRecipe = """
    Overcast System Paper Mode (iPhone Automation):
    1. Open Apple Shortcuts → Automation → + → App
    2. Choose Kindle, X, Substack, Safari, Mail → "Is Opened" → Run Immediately
    3. Actions:
       • Set White Point → Turn On (set Settings → Accessibility → Display → Reduce White Point to 80%)
       • Set Color Filters → Turn On (Grayscale, or Color Tint Red at night)
       • Set Night Shift → Turn On
    4. Repeat for "Is Closed" to turn them back Off automatically.
    """

    public var body: some View {
        NavigationStack {
            Form {
                Section("In-App Paper Display") {
                    Toggle("Paper Mode Active", isOn: $store.isEnabled)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(PaperPresetID.shippedPresets) { preset in
                                Button(preset.displayName) {
                                    store.selectPreset(preset)
                                }
                                .buttonStyle(.bordered)
                                .tint(store.config.presetID == preset ? .primary : .secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    VStack(alignment: .leading) {
                        Text("Sub-Minimum Dimmer: \(Int(round(store.config.softwareBrightness * 100)))%")
                        Slider(value: $store.config.softwareBrightness, in: 0.15...1.0)
                    }

                    VStack(alignment: .leading) {
                        Text("White Cap: \(Int(round(store.config.whiteCap * 100)))%")
                        Slider(value: $store.config.whiteCap, in: 0.40...1.0)
                    }

                    VStack(alignment: .leading) {
                        Text("Saturation: \(Int(round(store.config.saturation * 100)))%")
                        Slider(value: $store.config.saturation, in: 0.0...1.0)
                    }

                    Picker("Paper Texture", selection: $store.config.lightProfile.texture) {
                        ForEach(PaperTextureKind.allCases) { Text($0.displayName).tag($0) }
                    }

                    VStack(alignment: .leading) {
                        Text("Grain Opacity: \(Int(round(store.config.lightProfile.opacity * 100)))%")
                        Slider(value: $store.config.lightProfile.opacity, in: 0.0...0.30)
                    }

                    Picker("Desk Lamp", selection: $store.config.deskLamp) {
                        ForEach(DeskLampStyle.allCases) { Text($0.displayName).tag($0) }
                    }
                }

                Section("Safari Web Extension (Any Website)") {
                    Text("Overcast bundles a Safari Web Extension so every website in iOS Safari gets Paper, Colorsoft, Amber, Ember, and Red modes + SVG paper grain.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("Enable in iOS Settings → Apps → Safari → Extensions → Overcast → Allow on All Websites.")
                        .font(.footnote)
                }

                Section("System-Wide Mode for Kindle / X / Substack (30-Second Shortcuts Pack)") {
                    Text("Because iOS forbids third-party apps from drawing over other apps or writing Reduce White Point directly, pair iOS native Reduce White Point (80%) + Color Filters + Night Shift with a 1-time Shortcuts Automation:")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Text(shortcutRecipe)
                        .font(.system(.caption, design: .monospaced))
                        .padding(.vertical, 4)

                    Button("Open Apple Shortcuts App") {
                        if let u = URL(string: "shortcuts://create-shortcut") {
                            openURL(u)
                        }
                    }

                    Button(copiedRecipe ? "Copied Automation Recipe ✓" : "Copy 30-Second Setup Steps") {
                        UIPasteboard.general.string = shortcutRecipe
                        copiedRecipe = true
                    }
                }
            }
            .navigationTitle("Paper Optics")
        }
    }
}
