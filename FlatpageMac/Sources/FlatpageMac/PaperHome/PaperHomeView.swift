import AppKit
import FlatpageCore
import SwiftUI

public enum PaperAppKind: String, CaseIterable, Identifiable, Equatable {
    case books = "Books"
    case writer = "Notes"
    case notebook = "Notebook"
    case browser = "Browser"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .books: return "book.closed"
        case .writer: return "doc.text"
        case .notebook: return "pencil.and.outline"
        case .browser: return "globe"
        }
    }
}

private struct PinnedMacApp: Identifiable, Equatable {
    var id: String { path }
    let name: String
    let path: String
}

/// Full-screen Phos-inspired calm Paper Computer shell:
/// Home Screen (clock, ink wash, pinned apps, Now Playing, Universal Search),
/// Split Screen (any 2 apps with draggable 20%–80% divider), Recents Card Switcher (⌃↑),
/// Swipe/Keyboard navigation (⌃↓ Home, ⌃←→ Switch, ⌘Space Search), Paper Notifications, and Pinned Bottom Bar.
@MainActor
public final class PaperHomeWindowController {
    private final class KeyHandlingWindow: NSWindow {
        var onCommandShortcut: ((NSEvent) -> Bool)?
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if onCommandShortcut?(event) == true { return true }
            return super.performKeyEquivalent(with: event)
        }
    }

    private unowned let controller: FlatpageController
    private let browserModel: CalmBrowserModel
    private let navState = PaperHomeNavState()
    private var window: KeyHandlingWindow?

    public init(controller: FlatpageController) {
        self.controller = controller
        self.browserModel = CalmBrowserModel(focusEngine: controller.focusEngine, libraryStore: controller.libraryStore)
    }

    public func show() {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let rect = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let win = window ?? {
            let w = KeyHandlingWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .floating // Sits smoothly below the click-through paper grain overlay (.screenSaver)!
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.isOpaque = true
            w.backgroundColor = NSColor(calibratedRed: 0.945, green: 0.933, blue: 0.898, alpha: 1.0)
            w.onCommandShortcut = { [weak self] event in
                self?.handleShortcut(event) ?? false
            }
            let root = PaperHomeView(
                controller: controller,
                nav: navState,
                browserModel: browserModel,
                onExitToLiteMode: { [weak self] in
                    self?.controller.closePaperHome()
                }
            )
            w.contentView = NSHostingView(rootView: root)
            window = w
            return w
        }()

        win.setFrame(rect, display: true)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func hide() {
        window?.orderOut(nil)
    }

    private func handleShortcut(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // ⌃↑ Recents
        if flags == .control && event.keyCode == 126 {
            HotkeyAndBrightnessController.performHapticClick()
            navState.showRecents.toggle()
            return true
        }
        // ⌃↓ Home
        if flags == .control && event.keyCode == 125 {
            HotkeyAndBrightnessController.performHapticClick()
            navState.goHome()
            return true
        }
        // ⌃← / ⌃→ Switch open apps
        if flags == .control && (event.keyCode == 123 || event.keyCode == 124) {
            HotkeyAndBrightnessController.performHapticClick()
            navState.cycleOpenApps(forward: event.keyCode == 124)
            return true
        }
        // ⌘Space or ⌘K Universal Search
        if flags == .command && (event.keyCode == 49 || event.keyCode == 40) {
            HotkeyAndBrightnessController.performHapticClick()
            navState.showSearchOverlay.toggle()
            return true
        }
        // Esc exits Recents / Search
        if event.keyCode == 53 {
            if navState.showSearchOverlay { navState.showSearchOverlay = false; return true }
            if navState.showRecents { navState.showRecents = false; return true }
        }
        return false
    }
}

@MainActor
public final class PaperHomeNavState: ObservableObject {
    @Published public var primaryApp: PaperAppKind? = nil // nil == Home screen
    @Published public var secondaryApp: PaperAppKind? = nil // non-nil == Split Screen!
    @Published public var splitRatio: CGFloat = 0.52 // 0.20 ... 0.80
    @Published public var openApps: [PaperAppKind] = [.books, .writer]
    @Published public var showRecents: Bool = false
    @Published public var showSearchOverlay: Bool = false
    @Published public var showNotificationsDrawer: Bool = false
    @Published public var selectedBookID: UUID? = nil
    @Published public var selectedNotePath: String? = nil

    public func openApp(_ app: PaperAppKind, splitIfOptionHeld: Bool = false) {
        HotkeyAndBrightnessController.performHapticClick()
        if !openApps.contains(app) { openApps.append(app) }
        showRecents = false
        showSearchOverlay = false

        let optHeld = splitIfOptionHeld || NSEvent.modifierFlags.contains(.option)
        if optHeld, let primary = primaryApp, primary != app {
            secondaryApp = app
        } else {
            primaryApp = app
            if secondaryApp == app { secondaryApp = nil }
        }
    }

    public func closeApp(_ app: PaperAppKind) {
        openApps.removeAll { $0 == app }
        if secondaryApp == app { secondaryApp = nil }
        if primaryApp == app {
            primaryApp = secondaryApp ?? openApps.last
            secondaryApp = nil
        }
    }

    public func goHome() {
        primaryApp = nil
        secondaryApp = nil
        showRecents = false
        showSearchOverlay = false
    }

    public func swapSplitSides() {
        guard let a = primaryApp, let b = secondaryApp else { return }
        primaryApp = b
        secondaryApp = a
        HotkeyAndBrightnessController.performHapticClick()
    }

    public func cycleOpenApps(forward: Bool) {
        guard !openApps.isEmpty else { return }
        showRecents = false
        if let cur = primaryApp, let idx = openApps.firstIndex(of: cur) {
            let next = (idx + (forward ? 1 : -1) + openApps.count) % openApps.count
            primaryApp = openApps[next]
        } else {
            primaryApp = openApps.first
        }
    }
}

public struct PaperHomeView: View {
    @ObservedObject var controller: FlatpageController
    @ObservedObject var nav: PaperHomeNavState
    @ObservedObject var browserModel: CalmBrowserModel
    let onExitToLiteMode: () -> Void

    @State private var now: Date = Date()
    @State private var searchQuery: String = ""
    @State private var nowPlayingText: String? = nil
    @State private var inkDriftPhase: CGFloat = 0

    private let clockTimer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()
    private var paperBG: Color { Color(red: 0.948, green: 0.936, blue: 0.902) }
    private var ink: Color { Color(white: 0.13) }
    private var mutedInk: Color { Color(white: 0.44) }

    private let pinnedMacApps: [PinnedMacApp] = [
        PinnedMacApp(name: "Mail", path: "/System/Applications/Mail.app"),
        PinnedMacApp(name: "Messages", path: "/System/Applications/Messages.app"),
        PinnedMacApp(name: "Calendar", path: "/System/Applications/Calendar.app"),
        PinnedMacApp(name: "Reminders", path: "/System/Applications/Reminders.app"),
        PinnedMacApp(name: "Music", path: "/System/Applications/Music.app"),
        PinnedMacApp(name: "Finder", path: "/System/Library/CoreServices/Finder.app")
    ]

    public var body: some View {
        ZStack {
            paperBG.ignoresSafeArea()

            VStack(spacing: 0) {
                topStatusBar
                Divider().overlay(Color.black.opacity(0.08))

                ZStack {
                    if let left = nav.primaryApp {
                        if let right = nav.secondaryApp {
                            splitWorkspace(left: left, right: right)
                        } else {
                            appBody(for: left)
                        }
                    } else {
                        homeCanvas
                    }

                    if nav.showRecents {
                        recentsOverlay
                    }

                    if nav.showSearchOverlay {
                        universalSearchOverlay
                    }

                    if nav.showNotificationsDrawer {
                        notificationsOverlay
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().overlay(Color.black.opacity(0.08))
                bottomDockBar
            }
        }
        .onReceive(clockTimer) { t in
            now = t
            if nav.primaryApp == nil {
                inkDriftPhase += 0.15
                refreshNowPlaying()
            }
        }
        .onAppear {
            refreshNowPlaying()
        }
    }

    // MARK: - Top Ink Status Bar

    private var topStatusBar: some View {
        HStack(spacing: 14) {
            Button {
                nav.goHome()
                HotkeyAndBrightnessController.performHapticClick()
            } label: {
                Text(nav.primaryApp?.rawValue ?? "Flatpage Home")
                    .font(.system(size: 12.5, weight: .semibold, design: .serif))
                    .foregroundStyle(ink)
            }
            .buttonStyle(.plain)

            if let right = nav.secondaryApp {
                Text("· Split with \(right.rawValue)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(mutedInk)
                Button("Swap") { nav.swapSplitSides() }
                    .font(.system(size: 11)).foregroundStyle(ink).buttonStyle(.plain)
                Button("End Split") { nav.secondaryApp = nil }
                    .font(.system(size: 11)).foregroundStyle(mutedInk).buttonStyle(.plain)
            }

            Spacer()

            // Active Focus timer pill
            if controller.focusEngine.focusSession.isActive {
                let mins = max(1, Int(ceil(controller.focusEngine.focusSession.remainingSeconds() / 60)))
                Text("Focus · \(mins)m")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(paperBG)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(ink))
            }

            // Quick Optical Mode cycler
            Menu {
                ForEach(PaperPresetID.shippedPresets) { p in
                    Button(p.fullLabel) { controller.selectPreset(p) }
                }
                Divider()
                Button("Art Mode") { controller.artModeController.presentNow() }
                Button("Display Settings…") { controller.openSettingsWindow(initialTab: .display) }
            } label: {
                Text(controller.activeStatusSummary)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(ink)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Button {
                nav.showNotificationsDrawer.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: controller.focusEngine.notificationsPaused ? "bell.slash" : "bell")
                    if !controller.focusEngine.recentNotifications.isEmpty {
                        Text("\(controller.focusEngine.recentNotifications.count)")
                            .font(.system(size: 10.5, design: .monospaced))
                    }
                }
                .foregroundStyle(ink)
            }
            .buttonStyle(.plain)

            Text("\(controller.displayManager.batteryPercent)%")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(mutedInk)

            Text(formattedTime(now))
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(ink)

            Button {
                onExitToLiteMode()
            } label: {
                Text("Desktop (Lite)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.black.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Return to normal macOS desktop while keeping the paper screen (⌘⇧H)")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(Color(red: 0.935, green: 0.922, blue: 0.888))
    }

    // MARK: - Calm Home Screen Canvas

    private var homeCanvas: some View {
        ZStack {
            // Subtle slowly-moving ink contour drawing (updates gently every 15s, 0% GPU!)
            GeometryReader { geo in
                Canvas { ctx, size in
                    let width = max(size.width, 1)
                    let height = size.height
                    for i in 0..<7 {
                        let fi = CGFloat(i)
                        var path = Path()
                        let baseY = height * (0.28 + fi * 0.09)
                        path.move(to: CGPoint(x: 0, y: baseY))
                        var x: CGFloat = 0
                        while x <= width {
                            let nx = x / width
                            let waveA = sin(nx * CGFloat.pi * 2.2 + fi * 0.8 + inkDriftPhase) * (18.0 + fi * 4.0)
                            let waveB = cos(nx * CGFloat.pi * 4.0 - fi) * 7.0
                            path.addLine(to: CGPoint(x: x, y: baseY + waveA + waveB))
                            x += 28
                        }
                        let alpha = 0.045 - Double(i) * 0.004
                        ctx.stroke(path, with: .color(Color.black.opacity(alpha)), lineWidth: 1.0)
                    }
                }
            }
            .allowsHitTesting(false)

            HStack(alignment: .top, spacing: 56) {
                // Left column: Clock + Date + Pinned Apps
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(formattedTime(now))
                            .font(.system(size: 56, weight: .light, design: .serif))
                            .foregroundStyle(ink)
                        Text(formattedDate(now))
                            .font(.system(size: 15, weight: .regular, design: .serif))
                            .foregroundStyle(mutedInk)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(PaperAppKind.allCases) { app in
                            Button {
                                nav.openApp(app)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: app.icon)
                                        .frame(width: 18)
                                    Text(app.rawValue)
                                        .font(.system(size: 18, weight: .regular, design: .serif))
                                }
                                .foregroundStyle(ink)
                                .padding(.vertical, 2)
                            }
                            .buttonStyle(.plain)
                        }

                        Divider().frame(width: 140).overlay(Color.black.opacity(0.1)).padding(.vertical, 4)

                        ForEach(pinnedMacApps) { app in
                            Button {
                                launchMacApp(path: app.path)
                            } label: {
                                Text(app.name)
                                    .font(.system(size: 15.5, weight: .regular, design: .serif))
                                    .foregroundStyle(mutedInk)
                                    .padding(.vertical, 1)
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            controller.openSettingsWindow(initialTab: .display)
                        } label: {
                            Text("Settings")
                                .font(.system(size: 15.5, weight: .regular, design: .serif))
                                .foregroundStyle(mutedInk)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(width: 240, alignment: .leading)

                // Right column: Search box + Reading resume + Focus card + Now Playing
                VStack(alignment: .leading, spacing: 22) {
                    // Search everything trigger
                    Button {
                        nav.showSearchOverlay = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(mutedInk)
                            Text("Search apps, notes, books, highlights — or press ⌘Space")
                                .font(.system(size: 13.5))
                                .foregroundStyle(mutedInk)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color(red: 0.975, green: 0.966, blue: 0.94))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.13), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    // Continue Reading Card
                    if let firstBook = controller.libraryStore.libraryItems.first {
                        Button {
                            nav.selectedBookID = firstBook.id
                            nav.openApp(.books)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("CONTINUE READING")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(mutedInk)
                                Text(firstBook.title)
                                    .font(.system(size: 20, weight: .medium, design: .serif))
                                    .foregroundStyle(ink)
                                if let latestHighlight = controller.libraryStore.highlights.first(where: { $0.libraryItemID == firstBook.id }) {
                                    Text("“\(latestHighlight.quote)”")
                                        .font(.system(size: 13, design: .serif))
                                        .foregroundStyle(mutedInk)
                                        .lineLimit(2)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(18)
                            .background(Color(red: 0.97, green: 0.96, blue: 0.935))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.1), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }

                    // Limits & Focus Quick Card
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("FOCUS & LIMITS")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(mutedInk)
                            if controller.focusEngine.focusSession.isActive {
                                let mins = max(1, Int(ceil(controller.focusEngine.focusSession.remainingSeconds() / 60)))
                                Text("Focus active · \(mins) min left")
                                    .font(.system(size: 15, weight: .medium, design: .serif))
                                    .foregroundStyle(ink)
                            } else {
                                Text("\(controller.focusEngine.blockedSites.count) sites · \(controller.focusEngine.appLimits.count) app rules")
                                    .font(.system(size: 14.5, design: .serif))
                                    .foregroundStyle(ink)
                            }
                        }
                        Spacer()
                        if !controller.focusEngine.focusSession.isActive {
                            Button("Start 25m Focus") {
                                controller.focusEngine.startFocusSession(minutes: 25, strict: false)
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(paperBG)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 6).fill(ink))
                            .buttonStyle(.plain)
                        }
                        Button("Manage") {
                            controller.openSettingsWindow(initialTab: .focus)
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(ink)
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                    .background(Color(red: 0.97, green: 0.96, blue: 0.935))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.1), lineWidth: 1))

                    // Now Playing strip (when Music or Spotify is playing)
                    if let np = nowPlayingText {
                        HStack(spacing: 10) {
                            Image(systemName: "waveform")
                                .foregroundStyle(mutedInk)
                            Text("Now playing · \(np)")
                                .font(.system(size: 12.5, design: .serif))
                                .foregroundStyle(ink)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.035))
                        .cornerRadius(7)
                    }
                }
                .frame(maxWidth: 540)
            }
            .padding(54)
        }
    }

    // MARK: - Split Screen (Draggable 20%–80% Divider)

    private func splitWorkspace(left: PaperAppKind, right: PaperAppKind) -> some View {
        GeometryReader { geo in
            let leftWidth = max(geo.size.width * 0.2, min(geo.size.width * 0.8, geo.size.width * nav.splitRatio))
            HStack(spacing: 0) {
                appBody(for: left)
                    .frame(width: leftWidth)

                // Draggable paper spine divider
                Rectangle()
                    .fill(Color.black.opacity(0.16))
                    .frame(width: 4)
                    .contentShape(Rectangle().inset(by: -4))
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { val in
                                let nextRatio = (leftWidth + val.translation.width) / max(geo.size.width, 1)
                                nav.splitRatio = min(max(nextRatio, 0.20), 0.80)
                            }
                    )

                appBody(for: right)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func appBody(for app: PaperAppKind) -> some View {
        switch app {
        case .books:
            PaperBooksView(store: controller.libraryStore, selectedItemID: $nav.selectedBookID)
        case .writer:
            PaperWriterView(store: controller.libraryStore, selectedNotePath: $nav.selectedNotePath)
        case .notebook:
            PaperNotebookView(store: controller.libraryStore)
        case .browser:
            PaperCalmBrowserView(model: browserModel, store: controller.libraryStore)
        }
    }

    // MARK: - Recents Card Switcher (⌃↑)

    private var recentsOverlay: some View {
        ZStack {
            Color(red: 0.92, green: 0.908, blue: 0.875).opacity(0.95)
                .ignoresSafeArea()
                .onTapGesture { nav.showRecents = false }

            VStack(spacing: 22) {
                Text("Recents")
                    .font(.system(size: 22, weight: .medium, design: .serif))
                    .foregroundStyle(ink)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 20) {
                        ForEach(nav.openApps) { app in
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Label(app.rawValue, systemImage: app.icon)
                                        .font(.system(size: 14, weight: .semibold, design: .serif))
                                        .foregroundStyle(ink)
                                    Spacer()
                                    Button {
                                        nav.closeApp(app)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 11))
                                            .foregroundStyle(mutedInk)
                                    }
                                    .buttonStyle(.plain)
                                }

                                Spacer()

                                Text(cardSnippet(for: app))
                                    .font(.system(size: 12.5, design: .serif))
                                    .foregroundStyle(mutedInk)
                                    .lineLimit(4)

                                Spacer()

                                HStack {
                                    Button("Open") { nav.openApp(app) }
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(paperBG)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(RoundedRectangle(cornerRadius: 5).fill(ink))
                                        .buttonStyle(.plain)

                                    if nav.primaryApp != nil && nav.primaryApp != app {
                                        Button("Split") { nav.openApp(app, splitIfOptionHeld: true) }
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(ink)
                                            .padding(.horizontal, 10).padding(.vertical, 5)
                                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.black.opacity(0.2), lineWidth: 1))
                                            .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(18)
                            .frame(width: 240, height: 220)
                            .background(Color(red: 0.975, green: 0.965, blue: 0.94))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.14), lineWidth: 1))
                            .shadow(color: .black.opacity(0.08), radius: 12, y: 6)
                        }
                    }
                    .padding(.horizontal, 40)
                }

                Text("⌃↑ Recents · ⌃↓ Home · ⌃←→ Switch · ⌥Click or Split for side-by-side")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(mutedInk)
            }
        }
    }

    // MARK: - Universal Search Overlay (⌘Space)

    private var universalSearchOverlay: some View {
        let results = controller.libraryStore.search(query: searchQuery)
        return ZStack {
            Color.black.opacity(0.22)
                .ignoresSafeArea()
                .onTapGesture { nav.showSearchOverlay = false }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(mutedInk)
                    TextField("Search apps, notes, books, articles, highlights…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, design: .serif))
                        .onSubmit {
                            if let first = results.first {
                                openSearchResult(first)
                            }
                        }
                    if !searchQuery.isEmpty {
                        Button("Clear") { searchQuery = "" }
                            .font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(mutedInk)
                    }
                }
                .padding(16)

                Divider().overlay(Color.black.opacity(0.1))

                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        if results.isEmpty && !searchQuery.isEmpty {
                            Text("No matches for “\(searchQuery)”")
                                .font(.system(size: 13))
                                .foregroundStyle(mutedInk)
                                .padding(16)
                        }
                        ForEach(results) { res in
                            Button {
                                openSearchResult(res)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(res.title)
                                            .font(.system(size: 13.5, weight: .medium, design: .serif))
                                            .foregroundStyle(ink)
                                        Text(res.snippet)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(mutedInk)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(res.kind.rawValue)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(mutedInk)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color.black.opacity(0.05))
                                        .cornerRadius(4)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 340)
            }
            .frame(width: 560)
            .background(Color(red: 0.97, green: 0.96, blue: 0.935))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.black.opacity(0.16), lineWidth: 1))
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.18), radius: 24, y: 12)
        }
    }

    // MARK: - Plain Paper Notifications Catch-Up Drawer

    private var notificationsOverlay: some View {
        HStack {
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Paper Notifications")
                        .font(.system(size: 14, weight: .semibold, design: .serif))
                        .foregroundStyle(ink)
                    Spacer()
                    Button(controller.focusEngine.notificationsPaused ? "Resume" : "Pause") {
                        controller.focusEngine.notificationsPaused.toggle()
                    }
                    .font(.system(size: 11.5)).buttonStyle(.plain).foregroundStyle(ink)
                    Button("Clear") {
                        controller.focusEngine.clearNotifications()
                    }
                    .font(.system(size: 11.5)).buttonStyle(.plain).foregroundStyle(mutedInk)
                }

                Divider().overlay(Color.black.opacity(0.1))

                if controller.focusEngine.recentNotifications.isEmpty {
                    Text("All quiet. Notifications arrive here as calm paper cards.")
                        .font(.system(size: 12.5, design: .serif))
                        .foregroundStyle(mutedInk)
                        .padding(.top, 12)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(controller.focusEngine.recentNotifications) { card in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(card.source.uppercased())
                                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(mutedInk)
                                        Spacer()
                                        Text(formattedTime(card.timestamp))
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(mutedInk)
                                    }
                                    Text(card.title)
                                        .font(.system(size: 13, weight: .semibold, design: .serif))
                                        .foregroundStyle(ink)
                                    Text(card.body)
                                        .font(.system(size: 12))
                                        .foregroundStyle(mutedInk)
                                }
                                .padding(12)
                                .background(Color(red: 0.98, green: 0.97, blue: 0.945))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.black.opacity(0.1), lineWidth: 1))
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding(18)
            .frame(width: 310)
            .background(Color(red: 0.94, green: 0.928, blue: 0.895))
            .overlay(Rectangle().fill(Color.black.opacity(0.12)).frame(width: 1), alignment: .leading)
        }
    }

    // MARK: - Bottom Pinned Dock Bar (Phone-Like Navigation + Force Touch Haptics)

    private var bottomDockBar: some View {
        HStack(spacing: 12) {
            Button {
                nav.goHome()
                HotkeyAndBrightnessController.performHapticClick()
            } label: {
                Label("Home", systemImage: "house")
                    .font(.system(size: 12, weight: nav.primaryApp == nil ? .semibold : .regular))
                    .foregroundStyle(ink)
            }
            .buttonStyle(.plain)

            Button {
                nav.showRecents.toggle()
                HotkeyAndBrightnessController.performHapticClick()
            } label: {
                Label("Recents", systemImage: "square.stack")
                    .font(.system(size: 12, weight: nav.showRecents ? .semibold : .regular))
                    .foregroundStyle(ink)
            }
            .buttonStyle(.plain)

            Divider().frame(height: 16)

            ForEach(PaperAppKind.allCases) { app in
                let isActive = nav.primaryApp == app || nav.secondaryApp == app
                Button {
                    nav.openApp(app)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: app.icon)
                        Text(app.rawValue)
                    }
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? paperBG : ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(isActive ? ink : Color.clear))
                }
                .buttonStyle(.plain)
                .help("Click to open · ⌥Click to open in Split Screen")
            }

            Spacer()

            Button {
                nav.showSearchOverlay.toggle()
                HotkeyAndBrightnessController.performHapticClick()
            } label: {
                Label("Search", systemImage: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(ink)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(Color(red: 0.935, green: 0.922, blue: 0.888))
    }

    // MARK: - Helpers

    private func openSearchResult(_ res: UniversalSearchResult) {
        nav.showSearchOverlay = false
        searchQuery = ""
        switch res.kind {
        case .macApp:
            launchMacApp(path: res.payloadID)
        case .note:
            nav.selectedNotePath = res.payloadID
            nav.openApp(.writer)
        case .book, .article, .highlight:
            if let uuid = UUID(uuidString: res.payloadID) {
                nav.selectedBookID = uuid
            }
            nav.openApp(.books)
        case .bookmark:
            browserModel.navigate(to: res.payloadID)
            nav.openApp(.browser)
        }
    }

    private func launchMacApp(path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func cardSnippet(for app: PaperAppKind) -> String {
        switch app {
        case .books:
            return controller.libraryStore.libraryItems.first?.title ?? "EPUB, PDF & Markdown library"
        case .writer:
            return controller.libraryStore.notes.first?.body.prefix(120).description ?? "Plain Markdown notes"
        case .notebook:
            return "\(controller.libraryStore.notebooks.first?.strokes.count ?? 0) ink strokes"
        case .browser:
            return browserModel.pageTitle
        }
    }

    private func formattedTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        return f.string(from: date)
    }

    private func formattedDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d"
        return f.string(from: date)
    }

    private func refreshNowPlaying() {
        let script = """
        if application "Music" is running then
            tell application "Music"
                if player state is playing then return (name of current track) & " — " & (artist of current track)
            end tell
        end if
        if application "Spotify" is running then
            tell application "Spotify"
                if player state is playing then return (name of current track) & " — " & (artist of current track)
            end tell
        end if
        return ""
        """
        var err: NSDictionary?
        if let ascr = NSAppleScript(source: script) {
            let res = ascr.executeAndReturnError(&err).stringValue ?? ""
            nowPlayingText = (err == nil && !res.isEmpty) ? res : nil
        }
    }
}
