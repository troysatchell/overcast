import AppKit
import FlatpageCore
import Metal
import MetalKit
import QuartzCore

/// Static, 0%-idle-GPU Metal renderer for all 10 procedural paper textures + 6 Desk Lamp ambiances.
@MainActor
public final class StaticPaperMetalView: MTKView, MTKViewDelegate {
    private let commandQueue: MTLCommandQueue?
    private let pipelineState: MTLRenderPipelineState?

    private var textureKind: PaperTextureKind = .cottonPaper
    private var grainOpacity: Float = 0.06
    private var lampStyle: DeskLampStyle = .off
    private var lampIntensity: Float = 0.0
    private var isDarkAppearance: Bool = false
    private var backingScale: Float = 2.0

    public override init(frame: NSRect, device: MTLDevice?) {
        self.commandQueue = device?.makeCommandQueue()
        self.pipelineState = Self.buildPipeline(device: device)
        super.init(frame: frame, device: device)

        // Strict 0% idle GPU configuration
        self.isPaused = true
        self.enableSetNeedsDisplay = true
        self.framebufferOnly = true
        self.autoResizeDrawable = true
        self.colorPixelFormat = .bgra8Unorm
        self.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        self.layer?.isOpaque = false
        self.delegate = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func buildPipeline(device: MTLDevice?) -> MTLRenderPipelineState? {
        guard let device,
              let library = try? device.makeLibrary(source: PaperShaderSource.metalSource, options: nil),
              let vertexFn = library.makeFunction(name: "flatpage_fullscreen_vertex"),
              let fragmentFn = library.makeFunction(name: "flatpage_paper_fragment") else {
            return nil
        }

        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vertexFn
        desc.fragmentFunction = fragmentFn
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].rgbBlendOperation = .add
        desc.colorAttachments[0].alphaBlendOperation = .add
        desc.colorAttachments[0].sourceRGBBlendFactor = .one
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].sourceAlphaBlendFactor = .one
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

        return try? device.makeRenderPipelineState(descriptor: desc)
    }

    public func update(
        textureKind: PaperTextureKind,
        grainOpacity: Double,
        lampStyle: DeskLampStyle,
        lampIntensity: Double,
        isDarkAppearance: Bool,
        backingScale: CGFloat
    ) {
        self.textureKind = textureKind
        self.grainOpacity = Float(grainOpacity)
        self.lampStyle = lampStyle
        self.lampIntensity = Float(lampIntensity)
        self.isDarkAppearance = isDarkAppearance
        self.backingScale = Float(max(backingScale, 1.0))

        let needsRender = grainOpacity > 0.001 || (lampStyle != .off && lampIntensity > 0.001)
        self.isHidden = !needsRender
        if needsRender {
            self.setNeedsDisplay(self.bounds)
        }
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if !isHidden {
            setNeedsDisplay(bounds)
        }
    }

    public func draw(in view: MTKView) {
        guard !isHidden,
              let pipelineState,
              let commandQueue,
              let drawable = view.currentDrawable,
              let renderPass = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else {
            return
        }

        var uniforms = PaperShaderSource.PackedPaperUniforms(
            viewportWidth: Float(max(drawableSize.width, 1)),
            viewportHeight: Float(max(drawableSize.height, 1)),
            backingScale: backingScale,
            textureKind: textureKind,
            grainOpacity: grainOpacity,
            lampStyle: lampStyle,
            lampIntensity: lampIntensity,
            isDarkAppearance: isDarkAppearance,
            seed: 1.37
        )

        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PaperShaderSource.PackedPaperUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

/// Manages one click-through, screenshot-invisible (`sharingType = .none`) overlay `NSWindow` per enabled `NSScreen`.
/// Combines continuous per-display `CABackdropLayer` desaturation (0-100%) + 0%-idle-GPU Metal paper grain & Desk Lamp.
@MainActor
public final class OverlayWindowController {
    @MainActor
    private final class DisplayOverlay {
        let displayID: CGDirectDisplayID
        let window: NSWindow
        let backdropLayer: CALayer?
        let metalView: StaticPaperMetalView

        init(screen: NSScreen, displayID: CGDirectDisplayID, device: MTLDevice?) {
            self.displayID = displayID
            let frame = screen.frame

            let win = NSWindow(
                contentRect: frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hasShadow = false
            win.ignoresMouseEvents = true
            win.level = .screenSaver
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            win.sharingType = .none // Guarantees screenshots, Zoom, Loom stay 100% untinted
            win.animationBehavior = .none

            let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
            container.wantsLayer = true
            container.autoresizingMask = [.width, .height]
            let rootLayer = CALayer()
            rootLayer.frame = container.bounds
            rootLayer.backgroundColor = NSColor.clear.cgColor
            container.layer = rootLayer

            // Continuous 0%-100% per-display WindowServer desaturation via CABackdropLayer + CAFilter("colorSaturate")
            var createdBackdrop: CALayer?
            if let backdropCls = NSClassFromString("CABackdropLayer") as? CALayer.Type {
                let backdrop = backdropCls.init()
                backdrop.frame = rootLayer.bounds
                backdrop.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
                backdrop.setValue(true, forKey: "windowServerAware")
                backdrop.setValue(1.0, forKey: "scale")
                backdrop.isHidden = true
                rootLayer.addSublayer(backdrop)
                createdBackdrop = backdrop
            }
            self.backdropLayer = createdBackdrop

            let mtk = StaticPaperMetalView(frame: container.bounds, device: device)
            mtk.autoresizingMask = [.width, .height]
            container.addSubview(mtk)
            self.metalView = mtk

            win.contentView = container
            self.window = win
        }

        func updateFrame(for screen: NSScreen) {
            if window.frame != screen.frame {
                window.setFrame(screen.frame, display: false)
                backdropLayer?.frame = window.contentView?.bounds ?? .zero
            }
        }

        func updateOptics(
            config: OpticalConfig,
            isDarkAppearance: Bool,
            screen: NSScreen,
            skipBackdropDesaturation: Bool
        ) {
            updateFrame(for: screen)

            // 1. Update continuous per-display saturation backdrop layer
            if let backdrop = backdropLayer {
                if skipBackdropDesaturation || config.saturation >= 0.999 {
                    backdrop.isHidden = true
                    backdrop.filters = nil
                } else {
                    if let filterCls = NSClassFromString("CAFilter") as? NSObject.Type {
                        let sel = NSSelectorFromString("filterWithType:")
                        if filterCls.responds(to: sel),
                           let satFilter = filterCls.perform(sel, with: "colorSaturate")?.takeUnretainedValue() as? NSObject {
                            satFilter.setValue(NSNumber(value: config.saturation), forKey: "inputAmount")
                            backdrop.filters = [satFilter]
                            backdrop.isHidden = false
                        }
                    }
                }
            }

            // 2. Update static Metal paper grain + Desk Lamp (draws ONCE, 0% idle GPU)
            let profile = config.activeTextureProfile(isDarkAppearance: isDarkAppearance)
            metalView.update(
                textureKind: profile.texture,
                grainOpacity: profile.opacity,
                lampStyle: config.deskLamp,
                lampIntensity: config.deskLampIntensity,
                isDarkAppearance: isDarkAppearance,
                backingScale: screen.backingScaleFactor
            )

            let needsWindow = !(backdropLayer?.isHidden ?? true) || !metalView.isHidden
            if needsWindow {
                window.orderFrontRegardless()
            } else {
                window.orderOut(nil)
            }
        }

        func hide() {
            backdropLayer?.isHidden = true
            backdropLayer?.filters = nil
            metalView.isHidden = true
            window.orderOut(nil)
        }
    }

    private let metalDevice: MTLDevice? = MTLCreateSystemDefaultDevice()
    private var overlays: [CGDirectDisplayID: DisplayOverlay] = [:]

    public init() {}

    public func sync(
        config: OpticalConfig,
        enabledDisplayIDs: Set<CGDirectDisplayID>,
        isDarkAppearance: Bool,
        skipBackdropDesaturation: Bool
    ) {
        let screensByID = Self.currentScreensByDisplayID()

        // Remove overlays for disconnected displays
        for id in Array(overlays.keys) where screensByID[id] == nil {
            overlays[id]?.hide()
            overlays.removeValue(forKey: id)
        }

        for (id, screen) in screensByID {
            if enabledDisplayIDs.contains(id) {
                let overlay = overlays[id] ?? {
                    let created = DisplayOverlay(screen: screen, displayID: id, device: metalDevice)
                    overlays[id] = created
                    return created
                }()
                overlay.updateOptics(
                    config: config,
                    isDarkAppearance: isDarkAppearance,
                    screen: screen,
                    skipBackdropDesaturation: skipBackdropDesaturation
                )
            } else {
                overlays[id]?.hide()
            }
        }
    }

    public func hideAll() {
        for overlay in overlays.values {
            overlay.hide()
        }
    }

    private static func currentScreensByDisplayID() -> [CGDirectDisplayID: NSScreen] {
        var result: [CGDirectDisplayID: NSScreen] = [:]
        for screen in NSScreen.screens {
            if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                result[num.uint32Value] = screen
            }
        }
        return result
    }
}
