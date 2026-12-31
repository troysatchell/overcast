import FlatpageCore
import Metal
import MetalKit
import SwiftUI
import UIKit

/// Static 0%-idle-GPU Metal paper grain + Desk Lamp renderer on iOS using shared `FlatpageCore` shaders.
@MainActor
public final class IOSStaticPaperMetalView: MTKView, MTKViewDelegate {
    private let commandQueue: MTLCommandQueue?
    private let pipelineState: MTLRenderPipelineState?

    private var textureKind: PaperTextureKind = .cottonPaper
    private var grainOpacity: Float = 0.06
    private var lampStyle: DeskLampStyle = .off
    private var lampIntensity: Float = 0.0
    private var isDark: Bool = false

    public override init(frame: CGRect, device: MTLDevice?) {
        self.commandQueue = device?.makeCommandQueue()
        self.pipelineState = Self.buildPipeline(device: device)
        super.init(frame: frame, device: device)
        self.isPaused = true
        self.enableSetNeedsDisplay = true
        self.isOpaque = false
        self.backgroundColor = .clear
        self.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        self.colorPixelFormat = .bgra8Unorm
        self.isUserInteractionEnabled = false
        self.delegate = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func buildPipeline(device: MTLDevice?) -> MTLRenderPipelineState? {
        guard let device,
              let lib = try? device.makeLibrary(source: PaperShaderSource.metalSource, options: nil),
              let vf = lib.makeFunction(name: "flatpage_fullscreen_vertex"),
              let ff = lib.makeFunction(name: "flatpage_paper_fragment") else { return nil }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vf
        desc.fragmentFunction = ff
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].sourceRGBBlendFactor = .one
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].sourceAlphaBlendFactor = .one
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        return try? device.makeRenderPipelineState(descriptor: desc)
    }

    public func update(texture: PaperTextureKind, opacity: Double, lamp: DeskLampStyle, lampIntensity: Double, isDark: Bool) {
        self.textureKind = texture
        self.grainOpacity = Float(opacity)
        self.lampStyle = lamp
        self.lampIntensity = Float(lampIntensity)
        self.isDark = isDark
        setNeedsDisplay()
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        setNeedsDisplay()
    }

    public func draw(in view: MTKView) {
        guard let pipelineState,
              let commandQueue,
              let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor,
              let cb = commandQueue.makeCommandBuffer(),
              let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return }

        var u = PaperShaderSource.PackedPaperUniforms(
            viewportWidth: Float(max(drawableSize.width, 1)),
            viewportHeight: Float(max(drawableSize.height, 1)),
            backingScale: Float(max(contentScaleFactor, 1)),
            textureKind: textureKind,
            grainOpacity: grainOpacity,
            lampStyle: lampStyle,
            lampIntensity: lampIntensity,
            isDarkAppearance: isDark
        )
        enc.setRenderPipelineState(pipelineState)
        enc.setFragmentBytes(&u, length: MemoryLayout<PaperShaderSource.PackedPaperUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cb.present(drawable)
        cb.commit()
    }
}

public struct IOSPaperMetalRepresentable: UIViewRepresentable {
    let texture: PaperTextureKind
    let opacity: Double
    let lamp: DeskLampStyle
    let lampIntensity: Double
    let isDark: Bool

    public func makeUIView(context: Context) -> IOSStaticPaperMetalView {
        IOSStaticPaperMetalView(frame: .zero, device: MTLCreateSystemDefaultDevice())
    }

    public func updateUIView(_ uiView: IOSStaticPaperMetalView, context: Context) {
        uiView.update(texture: texture, opacity: opacity, lamp: lamp, lampIntensity: lampIntensity, isDark: isDark)
    }
}

/// Complete in-app paper optics wrapper (Metal paper grain + Desk Lamp + sub-minimum white-point dimmer + warmth + black floor).
public struct IOSPaperOverlayModifier: ViewModifier {
    let config: OpticalConfig
    let enabled: Bool
    @Environment(\.colorScheme) private var colorScheme

    public func body(content: Content) -> some View {
        let isDark = (colorScheme == .dark)
        let profile = config.activeTextureProfile(isDarkAppearance: isDark)
        let tint = GammaCurve.channelMultipliers(kelvin: config.warmthKelvin, redOnlyMode: config.redOnlyMode)
        let dimmerAlpha = max(0, min(0.82, 1.0 - (config.whiteCap * config.softwareBrightness)))

        content
            .saturation(enabled ? config.saturation : 1.0)
            .overlay {
                if enabled {
                    ZStack {
                        // Subtle black-floor ink lift
                        Color(red: 0.94, green: 0.92, blue: 0.87)
                            .opacity(config.blackFloor)
                            .blendMode(.lighten)

                        // Warmth / Amber / Ember / Deep Red optical veil
                        Color(red: tint.r, green: tint.g, blue: tint.b)
                            .blendMode(.multiply)

                        // Sub-minimum white-point dimmer (dims smoothly below iOS minimum brightness!)
                        Color.black.opacity(dimmerAlpha)

                        // Shared procedural Metal paper grain + Desk Lamp (0% idle GPU)
                        IOSPaperMetalRepresentable(
                            texture: profile.texture,
                            opacity: profile.opacity,
                            lamp: config.deskLamp,
                            lampIntensity: config.deskLampIntensity,
                            isDark: isDark
                        )
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }
            }
    }
}
