import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Zero-permission global Carbon hotkeys + translucent Phos-style paper Brightness OSD HUD + Force Touch haptics.
@MainActor
public final class HotkeyAndBrightnessController {
    public enum HotkeyAction: UInt32 {
        case toggleFlatpage = 1       // ⌘⇧P
        case quickTrueColorPeek = 2   // ⌃⌥⌘⎋ (Phos exact shortcut!)
        case togglePaperHome = 3      // ⌘⇧H
        case launchArtMode = 4        // ⌘⇧A
        case brightnessDown = 5       // ⌃⌥⌘[
        case brightnessUp = 6         // ⌃⌥⌘]
        case toggleDayNightShift = 7  // ⌘⇧N
    }

    public var onAction: ((HotkeyAction) -> Void)?

    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    private nonisolated(unsafe) var hotKeyRefs: [EventHotKeyRef?] = []
    private var osdWindow: NSWindow?
    private var osdDismissTask: Task<Void, Never>?

    // Weak singleton bridge for C Carbon callback
    private static weak var activeInstance: HotkeyAndBrightnessController?

    public init() {
        Self.activeInstance = self
        registerAllHotkeys()
    }

    deinit {
        for ref in hotKeyRefs {
            if let ref { UnregisterEventHotKey(ref) }
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    public static func performHapticClick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func registerAllHotkeys() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, eventRef, _ in
            guard let eventRef else { return OSStatus(eventNotHandledErr) }
            var hkID = EventHotKeyID()
            let err = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            guard err == noErr, let action = HotkeyAction(rawValue: hkID.id) else {
                return OSStatus(eventNotHandledErr)
            }
            Task { @MainActor in
                HotkeyAndBrightnessController.activeInstance?.onAction?(action)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )

        let signature = OSType(0x464C5047) // 'FLPG'
        let bindings: [(HotkeyAction, UInt32, UInt32)] = [
            (.toggleFlatpage, UInt32(kVK_ANSI_P), UInt32(cmdKey | shiftKey)),
            (.quickTrueColorPeek, UInt32(kVK_Escape), UInt32(controlKey | optionKey | cmdKey)),
            (.togglePaperHome, UInt32(kVK_ANSI_H), UInt32(cmdKey | shiftKey)),
            (.launchArtMode, UInt32(kVK_ANSI_A), UInt32(cmdKey | shiftKey)),
            (.brightnessDown, UInt32(kVK_ANSI_LeftBracket), UInt32(controlKey | optionKey | cmdKey)),
            (.brightnessUp, UInt32(kVK_ANSI_RightBracket), UInt32(controlKey | optionKey | cmdKey)),
            (.toggleDayNightShift, UInt32(kVK_ANSI_N), UInt32(cmdKey | shiftKey))
        ]

        for (action, keyCode, modifiers) in bindings {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: signature, id: action.rawValue)
            RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
            hotKeyRefs.append(ref)
        }
    }

    /// Displays a crisp native-style paper OSD HUD (e.g. "Brightness 55% · Flicker-Free" or "True Color Peek").
    public func showHUD(icon: String, title: String, subtitle: String? = nil, progress: Double? = nil) {
        osdDismissTask?.cancel()

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let width: CGFloat = 220
        let height: CGFloat = progress != nil ? 128 : 96
        let origin = NSPoint(
            x: screen.frame.midX - width / 2,
            y: screen.frame.minY + 115
        )
        let rect = NSRect(origin: origin, size: NSSize(width: width, height: height))

        let win = osdWindow ?? {
            let w = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.ignoresMouseEvents = true
            w.level = .screenSaver + 1
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.sharingType = .none
            osdWindow = w
            return w
        }()

        win.setFrame(rect, display: true)
        let view = PaperHUDView(icon: icon, title: title, subtitle: subtitle, progress: progress)
        win.contentView = NSHostingView(rootView: view)
        win.alphaValue = 1.0
        win.orderFrontRegardless()

        osdDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_350_000_000)
            guard !Task.isCancelled else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                win.animator().alphaValue = 0.0
            }, completionHandler: {
                Task { @MainActor in
                    if win.alphaValue < 0.05 {
                        win.orderOut(nil)
                    }
                }
            })
        }
    }
}

private struct PaperHUDView: View {
    let icon: String
    let title: String
    let subtitle: String?
    let progress: Double?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Color(white: 0.14))

            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(white: 0.12))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(Color(white: 0.42))
                }
            }

            if let progress {
                HStack(spacing: 3) {
                    ForEach(0..<16, id: \.self) { idx in
                        let threshold = Double(idx + 1) / 16.0
                        RoundedRectangle(cornerRadius: 1)
                            .fill(progress >= threshold - 0.02 ? Color(white: 0.16) : Color(white: 0.78))
                            .frame(height: 5)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.96, green: 0.95, blue: 0.92).opacity(0.95))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.black.opacity(0.12), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
        .padding(8)
    }
}
