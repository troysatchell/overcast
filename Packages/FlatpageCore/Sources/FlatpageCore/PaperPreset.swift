import Foundation

/// Named presets combining original Flatpage presets + Phos modes (Paper, Sunset, Amber, Ember, Red).
public enum PaperPresetID: String, CaseIterable, Codable, Identifiable, Sendable {
    case cartaDay       // Phos "Paper" + Flatpage "Carta Day" default
    case warmPaperback  // Soft novel stock, slight color hints
    case colorsoft      // Muted pastel e-ink for web/docs/code
    case sunset         // Phos evening option: warm sunset
    case amber          // Phos evening default: lamp-lit amber
    case ember          // Phos night default: darker & dimmer before bed
    case deepRed        // Phos night option: pure red, near-zero blue light
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cartaDay: return "Paper"
        case .warmPaperback: return "Warm"
        case .colorsoft: return "Colorsoft"
        case .sunset: return "Sunset"
        case .amber: return "Amber"
        case .ember: return "Ember"
        case .deepRed: return "Red"
        case .custom: return "Custom"
        }
    }

    public var fullLabel: String {
        switch self {
        case .cartaDay: return "Carta Day (Paper)"
        case .warmPaperback: return "Warm Paperback"
        case .colorsoft: return "Colorsoft"
        case .sunset: return "Sunset"
        case .amber: return "Amber"
        case .ember: return "Ember"
        case .deepRed: return "Deep Red"
        case .custom: return "Custom"
        }
    }

    public var tagline: String {
        switch self {
        case .cartaDay: return "Classic Kindle daylight paper"
        case .warmPaperback: return "Soft novel stock, slight color hints"
        case .colorsoft: return "Muted pastel e-ink for docs & code"
        case .sunset: return "Gentle golden dusk warmth"
        case .amber: return "Reading under a warm lamp"
        case .ember: return "Darker & dimmer before bed"
        case .deepRed: return "Near-zero blue light after midnight"
        case .custom: return "Your tuned paper optics"
        }
    }

    public static var shippedPresets: [PaperPresetID] {
        [.cartaDay, .warmPaperback, .colorsoft, .sunset, .amber, .ember, .deepRed]
    }
}

/// Separate texture & opacity settings per Light/Dark appearance (Paperman feature).
public struct AppearanceTextureProfile: Codable, Equatable, Sendable {
    public var texture: PaperTextureKind
    public var opacity: Double // 0.0 ... 0.40

    public init(texture: PaperTextureKind, opacity: Double) {
        self.texture = texture
        self.opacity = Self.clampOpacity(opacity)
    }

    public static func clampOpacity(_ value: Double) -> Double {
        min(max(value, 0.0), 0.40)
    }
}

/// Complete optical configuration driving both LUT (GammaCurve) and Metal overlay (PaperGrain.metal).
public struct OpticalConfig: Codable, Equatable, Sendable {
    public var presetID: PaperPresetID
    public var whiteCap: Double          // 0.35 ... 1.00 (Highlight ceiling)
    public var blackFloor: Double        // 0.00 ... 0.14 (Ink lift)
    public var saturation: Double        // 0.00 ... 1.00 (0 = grayscale, 1 = full color)
    public var warmthKelvin: Double      // 1400 ... 6500
    public var redOnlyMode: Bool         // Phos Deep Red spectral cutoff
    public var matteStrength: Double     // 0.00 ... 1.00 (Phos Matte Paper highlight pull)
    public var softwareBrightness: Double // 0.15 ... 1.00 (Phos Flicker-Free software dimming)

    // Paper texture (supports separate light/dark profiles like Paperman)
    public var adaptTextureToAppearance: Bool
    public var lightProfile: AppearanceTextureProfile
    public var darkProfile: AppearanceTextureProfile

    // Desk Lamp ambiance (Paperman)
    public var deskLamp: DeskLampStyle
    public var deskLampIntensity: Double // 0.0 ... 1.0

    public init(
        presetID: PaperPresetID = .cartaDay,
        whiteCap: Double = 0.84,
        blackFloor: Double = 0.04,
        saturation: Double = 0.0,
        warmthKelvin: Double = 6000,
        redOnlyMode: Bool = false,
        matteStrength: Double = 0.25,
        softwareBrightness: Double = 1.0,
        adaptTextureToAppearance: Bool = true,
        lightProfile: AppearanceTextureProfile = AppearanceTextureProfile(texture: .cottonPaper, opacity: 0.06),
        darkProfile: AppearanceTextureProfile = AppearanceTextureProfile(texture: .monasticFelt, opacity: 0.09),
        deskLamp: DeskLampStyle = .off,
        deskLampIntensity: Double = 0.45
    ) {
        self.presetID = presetID
        self.whiteCap = min(max(whiteCap, 0.35), 1.0)
        self.blackFloor = min(max(blackFloor, 0.0), 0.14)
        self.saturation = min(max(saturation, 0.0), 1.0)
        self.warmthKelvin = min(max(warmthKelvin, 1400), 6500)
        self.redOnlyMode = redOnlyMode
        self.matteStrength = min(max(matteStrength, 0.0), 1.0)
        self.softwareBrightness = min(max(softwareBrightness, 0.15), 1.0)
        self.adaptTextureToAppearance = adaptTextureToAppearance
        self.lightProfile = lightProfile
        self.darkProfile = darkProfile
        self.deskLamp = deskLamp
        self.deskLampIntensity = min(max(deskLampIntensity, 0.0), 1.0)
    }

    public func activeTextureProfile(isDarkAppearance: Bool) -> AppearanceTextureProfile {
        if adaptTextureToAppearance && isDarkAppearance {
            return darkProfile
        }
        return lightProfile
    }

    public static func preset(_ id: PaperPresetID) -> OpticalConfig {
        switch id {
        case .cartaDay:
            return OpticalConfig(
                presetID: .cartaDay,
                whiteCap: 0.84,
                blackFloor: 0.04,
                saturation: 0.0,
                warmthKelvin: 6000,
                redOnlyMode: false,
                matteStrength: 0.25,
                lightProfile: AppearanceTextureProfile(texture: .cottonPaper, opacity: 0.06),
                darkProfile: AppearanceTextureProfile(texture: .monasticFelt, opacity: 0.09)
            )
        case .warmPaperback:
            return OpticalConfig(
                presetID: .warmPaperback,
                whiteCap: 0.80,
                blackFloor: 0.05,
                saturation: 0.15,
                warmthKelvin: 4500,
                redOnlyMode: false,
                matteStrength: 0.30,
                lightProfile: AppearanceTextureProfile(texture: .classicMatte, opacity: 0.07),
                darkProfile: AppearanceTextureProfile(texture: .sunbakedParchment, opacity: 0.10)
            )
        case .colorsoft:
            return OpticalConfig(
                presetID: .colorsoft,
                whiteCap: 0.85,
                blackFloor: 0.03,
                saturation: 0.35,
                warmthKelvin: 5200,
                redOnlyMode: false,
                matteStrength: 0.20,
                lightProfile: AppearanceTextureProfile(texture: .classicMatte, opacity: 0.05),
                darkProfile: AppearanceTextureProfile(texture: .carbonLedger, opacity: 0.08)
            )
        case .sunset:
            return OpticalConfig(
                presetID: .sunset,
                whiteCap: 0.78,
                blackFloor: 0.045,
                saturation: 0.12,
                warmthKelvin: 3800,
                redOnlyMode: false,
                matteStrength: 0.30,
                lightProfile: AppearanceTextureProfile(texture: .whisperWeave, opacity: 0.07),
                darkProfile: AppearanceTextureProfile(texture: .sunbakedParchment, opacity: 0.10)
            )
        case .amber:
            return OpticalConfig(
                presetID: .amber,
                whiteCap: 0.72,
                blackFloor: 0.05,
                saturation: 0.0,
                warmthKelvin: 2700,
                redOnlyMode: false,
                matteStrength: 0.35,
                lightProfile: AppearanceTextureProfile(texture: .sunbakedParchment, opacity: 0.08),
                darkProfile: AppearanceTextureProfile(texture: .sunbakedParchment, opacity: 0.10)
            )
        case .ember:
            return OpticalConfig(
                presetID: .ember,
                whiteCap: 0.58,
                blackFloor: 0.055,
                saturation: 0.0,
                warmthKelvin: 2000,
                redOnlyMode: false,
                matteStrength: 0.40,
                lightProfile: AppearanceTextureProfile(texture: .monasticFelt, opacity: 0.07),
                darkProfile: AppearanceTextureProfile(texture: .monasticFelt, opacity: 0.09)
            )
        case .deepRed:
            return OpticalConfig(
                presetID: .deepRed,
                whiteCap: 0.56,
                blackFloor: 0.03,
                saturation: 0.0,
                warmthKelvin: 1400,
                redOnlyMode: true,
                matteStrength: 0.30,
                lightProfile: AppearanceTextureProfile(texture: .monasticFelt, opacity: 0.06),
                darkProfile: AppearanceTextureProfile(texture: .monasticFelt, opacity: 0.08)
            )
        case .custom:
            return OpticalConfig(presetID: .custom)
        }
    }

    public static let neutral = OpticalConfig(
        presetID: .custom,
        whiteCap: 1.0,
        blackFloor: 0.0,
        saturation: 1.0,
        warmthKelvin: 6500,
        redOnlyMode: false,
        matteStrength: 0.0,
        softwareBrightness: 1.0,
        adaptTextureToAppearance: false,
        lightProfile: AppearanceTextureProfile(texture: .classicMatte, opacity: 0.0),
        darkProfile: AppearanceTextureProfile(texture: .classicMatte, opacity: 0.0),
        deskLamp: .off,
        deskLampIntensity: 0.0
    )
}
