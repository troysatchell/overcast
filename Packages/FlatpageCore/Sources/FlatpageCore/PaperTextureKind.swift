import Foundation

/// All 10 crafted paper & fabric textures (Paperman's 9 + Phos's Cotton Paper).
public enum PaperTextureKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case classicMatte
    case cottonPaper
    case whisperWeave
    case sunbakedParchment
    case saddleLinen
    case paintersPress
    case mulberryVeil
    case vellumMist
    case monasticFelt
    case carbonLedger

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classicMatte: return "Classic Matte"
        case .cottonPaper: return "Cotton Paper"
        case .whisperWeave: return "Whisper Weave"
        case .sunbakedParchment: return "Sunbaked Parchment"
        case .saddleLinen: return "Saddle Linen"
        case .paintersPress: return "Painter's Press"
        case .mulberryVeil: return "Mulberry Veil"
        case .vellumMist: return "Vellum Mist"
        case .monasticFelt: return "Monastic Felt"
        case .carbonLedger: return "Carbon Ledger"
        }
    }

    public var subtitle: String {
        switch self {
        case .classicMatte: return "Smooth diffused finish that softens harsh pixels and glare"
        case .cottonPaper: return "Fine rag cotton fiber grain like printed book stock"
        case .whisperWeave: return "Delicate tactile fabric weave with soft organic warmth"
        case .sunbakedParchment: return "Heavy aged manuscript grain bathed in warm amber"
        case .saddleLinen: return "Coarse natural linen weave with warm earthy tones"
        case .paintersPress: return "Cold-press watercolor paper tooth and surface depth"
        case .mulberryVeil: return "Sheer translucent fibers with a subtle plum undertone"
        case .vellumMist: return "Soft semi-translucent frosted vellum haze"
        case .monasticFelt: return "Dense close-cropped fiber surface, quiet and meditative"
        case .carbonLedger: return "Fine-ruled graphite surface for code and spreadsheets"
        }
    }

    /// Shader integer index passed to `PaperGrain.metal`.
    public var shaderIndex: UInt32 {
        switch self {
        case .classicMatte: return 0
        case .cottonPaper: return 1
        case .whisperWeave: return 2
        case .sunbakedParchment: return 3
        case .saddleLinen: return 4
        case .paintersPress: return 5
        case .mulberryVeil: return 6
        case .vellumMist: return 7
        case .monasticFelt: return 8
        case .carbonLedger: return 9
        }
    }

    /// Subtle intrinsic paper stock RGB tint (neutral = 1,1,1) blended gently in shader.
    public var stockTintRGB: (Float, Float, Float) {
        switch self {
        case .classicMatte: return (0.98, 0.975, 0.96)
        case .cottonPaper: return (0.99, 0.98, 0.955)
        case .whisperWeave: return (0.99, 0.97, 0.935)
        case .sunbakedParchment: return (1.00, 0.93, 0.80)
        case .saddleLinen: return (0.96, 0.91, 0.84)
        case .paintersPress: return (0.985, 0.975, 0.95)
        case .mulberryVeil: return (0.94, 0.89, 0.94)
        case .vellumMist: return (0.96, 0.97, 0.98)
        case .monasticFelt: return (0.93, 0.90, 0.86)
        case .carbonLedger: return (0.91, 0.93, 0.95)
        }
    }
}

/// All 6 Paperman Desk Lamp reading-light ambiances + Off.
public enum DeskLampStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case off
    case softCandlelight
    case midnightOil
    case nookLantern
    case gallerySpot
    case goldenHour
    case quietAurora

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .softCandlelight: return "Soft Candlelight"
        case .midnightOil: return "Midnight Oil"
        case .nookLantern: return "Nook Lantern"
        case .gallerySpot: return "Gallery Spot"
        case .goldenHour: return "Golden Hour"
        case .quietAurora: return "Quiet Aurora"
        }
    }

    public var shaderIndex: UInt32 {
        switch self {
        case .off: return 0
        case .softCandlelight: return 1
        case .midnightOil: return 2
        case .nookLantern: return 3
        case .gallerySpot: return 4
        case .goldenHour: return 5
        case .quietAurora: return 6
        }
    }
}

/// Curated Art Mode gallery styles (Paperman Art Mode).
public enum ArtStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case postImpressionism
    case pastoralLandscapes
    case classicalAndAsian
    case midCenturyAbstract
    case retroCosmic

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .postImpressionism: return "Post-Impressionism"
        case .pastoralLandscapes: return "Pastoral Landscapes"
        case .classicalAndAsian: return "Classical & Asian"
        case .midCenturyAbstract: return "Mid-Century & Abstract"
        case .retroCosmic: return "Retro Cosmic"
        }
    }

    public var shaderIndex: UInt32 {
        switch self {
        case .postImpressionism: return 0
        case .pastoralLandscapes: return 1
        case .classicalAndAsian: return 2
        case .midCenturyAbstract: return 3
        case .retroCosmic: return 4
        }
    }

    public var pairedTexture: PaperTextureKind {
        switch self {
        case .postImpressionism: return .paintersPress
        case .pastoralLandscapes: return .saddleLinen
        case .classicalAndAsian: return .mulberryVeil
        case .midCenturyAbstract: return .classicMatte
        case .retroCosmic: return .monasticFelt
        }
    }
}

public struct ArtworkPiece: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let style: ArtStyle
    public let seed: Float
    public let palettePrimary: [Float]   // RGB 0...1
    public let paletteSecondary: [Float] // RGB 0...1
    public let paletteAccent: [Float]    // RGB 0...1
    public let frameTone: String         // "walnut", "ebony", "oak", "gilt", "birch"

    public init(
        id: String,
        title: String,
        subtitle: String,
        style: ArtStyle,
        seed: Float,
        palettePrimary: [Float],
        paletteSecondary: [Float],
        paletteAccent: [Float],
        frameTone: String
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.style = style
        self.seed = seed
        self.palettePrimary = palettePrimary
        self.paletteSecondary = paletteSecondary
        self.paletteAccent = paletteAccent
        self.frameTone = frameTone
    }

    /// 22 curated procedural masterpieces spanning all 5 Art Mode styles.
    public static let gallery: [ArtworkPiece] = [
        // Post-Impressionism (5)
        ArtworkPiece(id: "rhone", title: "Starry Night Over the Rhône", subtitle: "Post-Impressionist Study · Arles", style: .postImpressionism, seed: 1.13, palettePrimary: [0.09, 0.16, 0.30], paletteSecondary: [0.16, 0.32, 0.44], paletteAccent: [0.95, 0.78, 0.32], frameTone: "gilt"),
        ArtworkPiece(id: "cypress", title: "Wheatfield with Cypresses", subtitle: "Post-Impressionist Study · Saint-Rémy", style: .postImpressionism, seed: 2.41, palettePrimary: [0.76, 0.67, 0.34], paletteSecondary: [0.35, 0.52, 0.58], paletteAccent: [0.15, 0.25, 0.18], frameTone: "walnut"),
        ArtworkPiece(id: "irises", title: "Garden of Irises", subtitle: "Post-Impressionist Study · Provence", style: .postImpressionism, seed: 3.77, palettePrimary: [0.22, 0.30, 0.58], paletteSecondary: [0.30, 0.46, 0.32], paletteAccent: [0.85, 0.64, 0.36], frameTone: "oak"),
        ArtworkPiece(id: "harbor", title: "Twilight at Honfleur", subtitle: "Post-Impressionist Study · Normandy", style: .postImpressionism, seed: 4.92, palettePrimary: [0.18, 0.24, 0.36], paletteSecondary: [0.68, 0.48, 0.40], paletteAccent: [0.92, 0.75, 0.50], frameTone: "walnut"),
        ArtworkPiece(id: "orchard", title: "Almond Blossoms in Spring", subtitle: "Post-Impressionist Study · Sunlit Sky", style: .postImpressionism, seed: 5.31, palettePrimary: [0.34, 0.60, 0.66], paletteSecondary: [0.92, 0.90, 0.85], paletteAccent: [0.46, 0.33, 0.24], frameTone: "birch"),

        // Pastoral Landscapes (5)
        ArtworkPiece(id: "walden-mist", title: "Morning Mist at Walden Pond", subtitle: "Pastoral Study · Dawn", style: .pastoralLandscapes, seed: 6.18, palettePrimary: [0.78, 0.80, 0.75], paletteSecondary: [0.32, 0.42, 0.35], paletteAccent: [0.86, 0.74, 0.55], frameTone: "oak"),
        ArtworkPiece(id: "highland-vale", title: "Autumn in the Highland Vale", subtitle: "Pastoral Study · Golden Ridge", style: .pastoralLandscapes, seed: 7.45, palettePrimary: [0.64, 0.42, 0.24], paletteSecondary: [0.36, 0.44, 0.38], paletteAccent: [0.88, 0.72, 0.46], frameTone: "walnut"),
        ArtworkPiece(id: "nordic-fjord", title: "Still Waters of the North", subtitle: "Pastoral Study · Dusk", style: .pastoralLandscapes, seed: 8.83, palettePrimary: [0.22, 0.30, 0.38], paletteSecondary: [0.62, 0.68, 0.70], paletteAccent: [0.84, 0.76, 0.66], frameTone: "ebony"),
        ArtworkPiece(id: "meadow-wind", title: "Wind Over the Clover Meadow", subtitle: "Pastoral Study · Late Summer", style: .pastoralLandscapes, seed: 9.21, palettePrimary: [0.48, 0.56, 0.36], paletteSecondary: [0.72, 0.78, 0.80], paletteAccent: [0.90, 0.82, 0.58], frameTone: "oak"),
        ArtworkPiece(id: "alpine-rain", title: "After Rain in the Valley", subtitle: "Pastoral Study · Silver Fog", style: .pastoralLandscapes, seed: 10.64, palettePrimary: [0.30, 0.36, 0.34], paletteSecondary: [0.70, 0.74, 0.72], paletteAccent: [0.54, 0.60, 0.50], frameTone: "walnut"),

        // Classical & Asian (4)
        ArtworkPiece(id: "sumi-peaks", title: "Distant Peaks in Winter Ink", subtitle: "Sumi-e Wash · Rice Paper", style: .classicalAndAsian, seed: 11.09, palettePrimary: [0.92, 0.89, 0.82], paletteSecondary: [0.24, 0.25, 0.26], paletteAccent: [0.68, 0.22, 0.18], frameTone: "ebony"),
        ArtworkPiece(id: "kyoto-bamboo", title: "Rain on Bamboo Grove", subtitle: "Ink Scroll · Mulberry Paper", style: .classicalAndAsian, seed: 12.55, palettePrimary: [0.89, 0.86, 0.78], paletteSecondary: [0.22, 0.28, 0.24], paletteAccent: [0.72, 0.30, 0.20], frameTone: "walnut"),
        ArtworkPiece(id: "ukiyo-wave", title: "Quiet Swell off Kanagawa", subtitle: "Woodblock Study · Indigo & Cream", style: .classicalAndAsian, seed: 13.72, palettePrimary: [0.14, 0.26, 0.42], paletteSecondary: [0.92, 0.88, 0.78], paletteAccent: [0.78, 0.56, 0.40], frameTone: "oak"),
        ArtworkPiece(id: "moon-pine", title: "Autumn Moon and Solitary Pine", subtitle: "Classical Wash · Silk", style: .classicalAndAsian, seed: 14.38, palettePrimary: [0.84, 0.78, 0.68], paletteSecondary: [0.20, 0.20, 0.22], paletteAccent: [0.96, 0.92, 0.80], frameTone: "ebony"),

        // Mid-Century & Abstract (4)
        ArtworkPiece(id: "rothko-ochre", title: "No. 14 — Ochre and Charcoal", subtitle: "Color Field · Linen", style: .midCenturyAbstract, seed: 15.14, palettePrimary: [0.78, 0.52, 0.22], paletteSecondary: [0.18, 0.17, 0.16], paletteAccent: [0.88, 0.74, 0.52], frameTone: "ebony"),
        ArtworkPiece(id: "bauhaus-arc", title: "Composition VII — Quiet Arcs", subtitle: "Mid-Century Geometric · Rag Paper", style: .midCenturyAbstract, seed: 16.62, palettePrimary: [0.92, 0.89, 0.83], paletteSecondary: [0.18, 0.22, 0.28], paletteAccent: [0.76, 0.32, 0.22], frameTone: "birch"),
        ArtworkPiece(id: "terracotta-study", title: "Terracotta & Sage Equilibrium", subtitle: "Modernist Print · Matte Stock", style: .midCenturyAbstract, seed: 17.88, palettePrimary: [0.74, 0.42, 0.30], paletteSecondary: [0.46, 0.54, 0.46], paletteAccent: [0.93, 0.89, 0.82], frameTone: "oak"),
        ArtworkPiece(id: "monolith-indigo", title: "Forms in Deep Indigo", subtitle: "Abstract Lithograph · Archival", style: .midCenturyAbstract, seed: 18.29, palettePrimary: [0.16, 0.20, 0.32], paletteSecondary: [0.85, 0.82, 0.76], paletteAccent: [0.72, 0.60, 0.42], frameTone: "ebony"),

        // Retro Cosmic (4)
        ArtworkPiece(id: "saturn-rings", title: "Cassini Horizon, 1979", subtitle: "Retro Cosmic · Observatory Print", style: .retroCosmic, seed: 19.44, palettePrimary: [0.08, 0.09, 0.14], paletteSecondary: [0.78, 0.58, 0.38], paletteAccent: [0.88, 0.76, 0.56], frameTone: "ebony"),
        ArtworkPiece(id: "lunar-eclipse", title: "Umbra Over Mare Tranquillitatis", subtitle: "Retro Cosmic · Lithograph", style: .retroCosmic, seed: 20.73, palettePrimary: [0.10, 0.10, 0.12], paletteSecondary: [0.64, 0.28, 0.20], paletteAccent: [0.92, 0.86, 0.76], frameTone: "walnut"),
        ArtworkPiece(id: "voyager-nebula", title: "Pale Blue Drift", subtitle: "Retro Cosmic · Silkscreen", style: .retroCosmic, seed: 21.15, palettePrimary: [0.07, 0.12, 0.18], paletteSecondary: [0.28, 0.50, 0.58], paletteAccent: [0.92, 0.68, 0.42], frameTone: "ebony"),
        ArtworkPiece(id: "solstice-orbit", title: "Solstice Orbit Chart", subtitle: "Retro Cosmic · Celestial Atlas", style: .retroCosmic, seed: 22.91, palettePrimary: [0.12, 0.11, 0.15], paletteSecondary: [0.82, 0.72, 0.54], paletteAccent: [0.62, 0.34, 0.26], frameTone: "gilt")
    ]

    public static func pieces(for style: ArtStyle) -> [ArtworkPiece] {
        gallery.filter { $0.style == style }
    }
}
