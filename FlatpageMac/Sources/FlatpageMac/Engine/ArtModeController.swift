import AppKit
import CoreGraphics
import FlatpageCore
import Metal
import MetalKit
import SwiftUI

/// Static 0%-idle-GPU Metal canvas rendering a museum masterpiece for Paperman-inspired Art Mode.
@MainActor
public final class StaticArtMetalView: MTKView, MTKViewDelegate {
    private let commandQueue: MTLCommandQueue?
    private let pipelineState: MTLRenderPipelineState?
    private var piece: ArtworkPiece

    public init(frame: NSRect, device: MTLDevice?, piece: ArtworkPiece) {
        self.piece = piece
        self.commandQueue = device?.makeCommandQueue()
        self.pipelineState = Self.buildPipeline(device: device)
        super.init(frame: frame, device: device)
        self.isPaused = true
        self.enableSetNeedsDisplay = true
        self.framebufferOnly = true
        self.colorPixelFormat = .bgra8Unorm
        self.delegate = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func buildPipeline(device: MTLDevice?) -> MTLRenderPipelineState? {
        guard let device,
              let library = try? device.makeLibrary(source: PaperShaderSource.metalSource, options: nil),
              let vfn = library.makeFunction(name: "flatpage_fullscreen_vertex"),
              let ffn = library.makeFunction(name: "flatpage_art_fragment") else {
            return nil
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vfn
        desc.fragmentFunction = ffn
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try? device.makeRenderPipelineState(descriptor: desc)
    }

    public func update(piece: ArtworkPiece) {
        self.piece = piece
        setNeedsDisplay(bounds)
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        setNeedsDisplay(bounds)
    }

    public func draw(in view: MTKView) {
        guard let pipelineState,
              let commandQueue,
              let drawable = view.currentDrawable,
              let renderPass = view.currentRenderPassDescriptor,
              let cb = commandQueue.makeCommandBuffer(),
              let enc = cb.makeRenderCommandEncoder(descriptor: renderPass) else { return }

        var uniforms = PaperShaderSource.PackedArtUniforms(
            viewportWidth: Float(max(drawableSize.width, 1)),
            viewportHeight: Float(max(drawableSize.height, 1)),
            piece: piece
        )
        enc.setRenderPipelineState(pipelineState)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<PaperShaderSource.PackedArtUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cb.present(drawable)
        cb.commit()
    }
}

private struct ArtCanvasRepresentable: NSViewRepresentable {
    let piece: ArtworkPiece
    let customImage: NSImage?

    func makeNSView(context: Context) -> NSView {
        if let customImage {
            let iv = NSImageView()
            iv.image = customImage
            iv.imageScaling = .scaleProportionallyUpOrDown
            return iv
        }
        return StaticArtMetalView(frame: .zero, device: MTLCreateSystemDefaultDevice(), piece: piece)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let mtk = nsView as? StaticArtMetalView {
            mtk.update(piece: piece)
        } else if let iv = nsView as? NSImageView {
            iv.image = customImage
        }
    }
}

private struct FramedArtGalleryView: View {
    let piece: ArtworkPiece
    let customImage: NSImage?
    let customTitle: String?
    let onNext: () -> Void
    let onPrev: () -> Void
    let onDismiss: () -> Void

    private var frameColor: Color {
        switch piece.frameTone {
        case "walnut": return Color(red: 0.25, green: 0.17, blue: 0.12)
        case "oak": return Color(red: 0.56, green: 0.43, blue: 0.29)
        case "gilt": return Color(red: 0.62, green: 0.50, blue: 0.28)
        case "birch": return Color(red: 0.78, green: 0.72, blue: 0.61)
        default: return Color(red: 0.11, green: 0.11, blue: 0.12) // ebony
        }
    }

    var body: some View {
        ZStack {
            // Warm museum gallery plaster wall
            LinearGradient(
                colors: [
                    Color(red: 0.90, green: 0.88, blue: 0.84),
                    Color(red: 0.83, green: 0.81, blue: 0.76)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer(minLength: 24)

                // Museum Frame + Archival Cotton Mat + Artwork
                ZStack {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(frameColor)
                        .shadow(color: Color.black.opacity(0.32), radius: 34, x: 0, y: 18)

                    // Beveled archival cotton mat
                    Rectangle()
                        .fill(Color(red: 0.955, green: 0.94, blue: 0.905))
                        .padding(22)
                        .overlay(
                            Rectangle()
                                .stroke(Color.black.opacity(0.14), lineWidth: 1)
                                .padding(22)
                        )

                    // Artwork recessed inner bevel
                    ArtCanvasRepresentable(piece: piece, customImage: customImage)
                        .aspectRatio(4.0 / 3.0, contentMode: .fit)
                        .overlay(
                            Rectangle()
                                .stroke(Color.black.opacity(0.22), lineWidth: 1.5)
                        )
                        .padding(66)
                }
                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                .frame(maxWidth: 1080, maxHeight: 740)

                // Gallery Wall Placard
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(customTitle ?? piece.title)
                            .font(.system(size: 14, weight: .semibold, design: .serif))
                            .foregroundStyle(Color(white: 0.16))
                        Text(customTitle != nil ? "Personal Gallery · \(piece.style.pairedTexture.displayName)" : "\(piece.subtitle) · \(piece.style.pairedTexture.displayName)")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(Color(white: 0.42))
                    }
                    Spacer(minLength: 24)
                    Text("← → Browse · Move or press Esc to wake")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color(white: 0.48))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Color(red: 0.96, green: 0.95, blue: 0.92).opacity(0.92))
                .overlay(Rectangle().stroke(Color.black.opacity(0.08), lineWidth: 1))
                .frame(maxWidth: 620)

                Spacer(minLength: 24)
            }
            .padding(40)
        }
        .contentShape(Rectangle())
        .onTapGesture { onDismiss() }
    }
}

private final class ArtGalleryWindow: NSWindow {
    var onKey: ((UInt16) -> Void)?
    var onMouseWake: (() -> Void)?
    private var initialMouse: NSPoint?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        onKey?(event.keyCode)
    }

    override func mouseMoved(with event: NSEvent) {
        let loc = NSEvent.mouseLocation
        if let start = initialMouse {
            let dist = hypot(loc.x - start.x, loc.y - start.y)
            if dist > 18 {
                onMouseWake?()
            }
        } else {
            initialMouse = loc
        }
    }

    override func mouseDown(with event: NSEvent) {
        onMouseWake?()
    }
}

/// Manages Paperman-inspired Art Mode: turns screens into framed paintings when idle or on demand.
@MainActor
public final class ArtModeController: ObservableObject {
    @Published public private(set) var isPresenting: Bool = false
    @Published public var isIdleTriggerEnabled: Bool = false
    @Published public var idleTimeoutMinutes: Int = 5
    @Published public var selectedStyle: ArtStyle = .postImpressionism
    @Published public var selectedPieceID: String = ArtworkPiece.gallery[0].id

    private var windows: [ArtGalleryWindow] = []
    private nonisolated(unsafe) var idleTimer: Timer?
    private var dismissedAt: Date = .distantPast
    private nonisolated(unsafe) var localKeyMonitor: Any?
    private var customImages: [(title: String, image: NSImage)] = []
    private var currentIndex: Int = 0

    public init() {
        startIdleWatchdog()
    }

    deinit {
        idleTimer?.invalidate()
        if let mon = localKeyMonitor { NSEvent.removeMonitor(mon) }
    }

    public var currentPiece: ArtworkPiece {
        ArtworkPiece.gallery.first { $0.id == selectedPieceID } ?? ArtworkPiece.gallery[0]
    }

    public func presentNow() {
        guard !isPresenting else { return }
        loadCustomGalleryImages()
        let pool = ArtworkPiece.pieces(for: selectedStyle)
        if let idx = pool.firstIndex(where: { $0.id == selectedPieceID }) {
            currentIndex = idx
        } else {
            currentIndex = 0
            if let first = pool.first { selectedPieceID = first.id }
        }
        rebuildWindows()
        isPresenting = true
    }

    public func dismiss() {
        guard isPresenting else { return }
        for win in windows {
            win.orderOut(nil)
        }
        windows.removeAll()
        isPresenting = false
        dismissedAt = Date()
    }

    public func nextArtwork() {
        let pool = ArtworkPiece.pieces(for: selectedStyle)
        let total = pool.count + customImages.count
        guard total > 0 else { return }
        currentIndex = (currentIndex + 1) % total
        if currentIndex < pool.count {
            selectedPieceID = pool[currentIndex].id
        }
        if isPresenting { rebuildWindows() }
    }

    public func previousArtwork() {
        let pool = ArtworkPiece.pieces(for: selectedStyle)
        let total = pool.count + customImages.count
        guard total > 0 else { return }
        currentIndex = (currentIndex - 1 + total) % total
        if currentIndex < pool.count {
            selectedPieceID = pool[currentIndex].id
        }
        if isPresenting { rebuildWindows() }
    }

    private func rebuildWindows() {
        for win in windows { win.orderOut(nil) }
        windows.removeAll()

        let pool = ArtworkPiece.pieces(for: selectedStyle)
        let piece: ArtworkPiece
        let customImg: NSImage?
        let customTitle: String?
        if currentIndex < pool.count {
            piece = pool[currentIndex]
            customImg = nil
            customTitle = nil
        } else if !customImages.isEmpty {
            let ci = customImages[(currentIndex - pool.count) % customImages.count]
            piece = pool.first ?? ArtworkPiece.gallery[0]
            customImg = ci.image
            customTitle = ci.title
        } else {
            piece = currentPiece
            customImg = nil
            customTitle = nil
        }

        for screen in NSScreen.screens {
            let win = ArtGalleryWindow(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            win.level = .screenSaver - 1 // Beneath paper grain overlay so real paper grain settles on the painting!
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            win.acceptsMouseMovedEvents = true
            win.sharingType = .readOnly

            win.onKey = { [weak self] keyCode in
                if keyCode == 124 { // Right arrow
                    self?.nextArtwork()
                } else if keyCode == 123 { // Left arrow
                    self?.previousArtwork()
                } else {
                    self?.dismiss()
                }
            }
            win.onMouseWake = { [weak self] in
                self?.dismiss()
            }

            let view = FramedArtGalleryView(
                piece: piece,
                customImage: customImg,
                customTitle: customTitle,
                onNext: { [weak self] in self?.nextArtwork() },
                onPrev: { [weak self] in self?.previousArtwork() },
                onDismiss: { [weak self] in self?.dismiss() }
            )
            win.contentView = NSHostingView(rootView: view)
            win.makeKeyAndOrderFront(nil)
            windows.append(win)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func loadCustomGalleryImages() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/Flatpage/Gallery", isDirectory: true)
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            customImages = []
            return
        }
        let exts: Set<String> = ["png", "jpg", "jpeg", "webp", "heic", "tiff"]
        customImages = urls
            .filter { exts.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in
                guard let img = NSImage(contentsOf: url) else { return nil }
                return (url.deletingPathExtension().lastPathComponent, img)
            }
    }

    private func startIdleWatchdog() {
        idleTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isIdleTriggerEnabled, !self.isPresenting else { return }
                if Date().timeIntervalSince(self.dismissedAt) < 15 { return }
                let anyEvent = CGEventType(rawValue: UInt32.max)!
                let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
                if idle >= Double(max(1, self.idleTimeoutMinutes) * 60) {
                    self.presentNow()
                }
            }
        }
    }
}
