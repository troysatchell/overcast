import Foundation

/// Pure 256-entry RGB gamma transfer table for `CGSetDisplayTransferByTable` and iOS previews.
public struct GammaTable: Equatable, Sendable {
    public let size: Int
    public let red: [Float]
    public let green: [Float]
    public let blue: [Float]

    public init(red: [Float], green: [Float], blue: [Float]) {
        precondition(red.count == green.count && green.count == blue.count, "Channel tables must match in size")
        self.size = red.count
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static func identity(size: Int = 256) -> GammaTable {
        let count = max(size, 2)
        let ramp = (0..<count).map { Float($0) / Float(count - 1) }
        return GammaTable(red: ramp, green: ramp, blue: ramp)
    }
}

/// Pure mathematical generator for Flatpage's hardware RGB LUT curves.
public enum GammaCurve {
    /// Converts color temperature in Kelvin (`1400K...6500K`) into normalized RGB channel multipliers.
    /// At `6500K`, returns `(1, 1, 1)`.
    public static func channelMultipliers(kelvin: Double, redOnlyMode: Bool) -> (r: Double, g: Double, b: Double) {
        if redOnlyMode {
            // Phos "Red" mode: strips >99% of circadian blue (446-477nm) while keeping crisp red readability.
            return (1.0, 0.08, 0.01)
        }

        let k = min(max(kelvin, 1400.0), 6500.0)
        if k >= 6499.0 {
            return (1.0, 1.0, 1.0)
        }

        // Tanner Helland blackbody approximation normalized so 6500K == (1, 1, 1).
        let temp = k / 100.0
        let rawR: Double = 255.0

        let rawG: Double
        if temp <= 66.0 {
            rawG = min(max(99.4708025861 * log(temp) - 161.1195681661, 0.0), 255.0)
        } else {
            rawG = 255.0
        }

        let rawB: Double
        if temp <= 19.0 {
            rawB = 0.0
        } else if temp >= 66.0 {
            rawB = 255.0
        } else {
            rawB = min(max(138.5177312231 * log(temp - 10.0) - 305.0447927307, 0.0), 255.0)
        }

        // Reference values at 6500K (temp = 65) so 6500K maps cleanly to (1.0, 1.0, 1.0).
        let refG = min(max(99.4708025861 * log(65.0) - 161.1195681661, 1.0), 255.0)
        let refB = min(max(138.5177312231 * log(55.0) - 305.0447927307, 1.0), 255.0)

        let r = rawR / 255.0
        let g = min(max(rawG / refG, 0.0), 1.0)
        let b = min(max(rawB / refB, 0.0), 1.0)
        return (r, g, b)
    }

    /// Generates a monotonic, bounded RGB transfer table for the given optical config.
    public static func generate(
        config: OpticalConfig,
        size: Int = 256,
        gammaExponent: Double = 1.0
    ) -> GammaTable {
        let count = max(size, 2)
        let whiteCap = min(max(config.whiteCap, 0.35), 1.0)
        let blackFloor = min(max(config.blackFloor, 0.0), min(0.14, whiteCap - 0.05))
        let matte = min(max(config.matteStrength, 0.0), 1.0)
        let brightness = min(max(config.softwareBrightness, 0.15), 1.0)
        let tint = channelMultipliers(kelvin: config.warmthKelvin, redOnlyMode: config.redOnlyMode)

        // Matte shoulder gently rolls off the brightest 15% of whites (like real matte print)
        // while keeping the curve strictly monotonic and preserving midtone text crispness.
        let effectiveWhite = whiteCap * (1.0 - matte * 0.08)
        let span = max(effectiveWhite - blackFloor, 0.01)

        var red = [Float](repeating: 0, count: count)
        var green = [Float](repeating: 0, count: count)
        var blue = [Float](repeating: 0, count: count)

        for i in 0..<count {
            let x = Double(i) / Double(count - 1)
            let curved = gammaExponent == 1.0 ? x : pow(x, gammaExponent)

            // Smooth highlight shoulder compression when matte > 0 (monotonic for all matte in 0...1).
            let matteAdjusted: Double
            if matte > 0.0001 {
                // Blend linear with gentle concave paper tone curve (strictly increasing on [0, 1])
                let shoulder = curved - 0.10 * matte * (curved * curved * curved - curved * 0.15)
                let minS = 0.0
                let maxS = 1.0 - 0.10 * matte * (1.0 - 0.15)
                matteAdjusted = min(max((shoulder - minS) / max(maxS - minS, 0.01), 0.0), 1.0)
            } else {
                matteAdjusted = curved
            }

            let baseLuma = blackFloor + matteAdjusted * span
            let rVal = min(max(baseLuma * tint.r * brightness, 0.0), 1.0)
            let gVal = min(max(baseLuma * tint.g * brightness, 0.0), 1.0)
            let bVal = min(max(baseLuma * tint.b * brightness, 0.0), 1.0)

            // Enforce monotonic guarantee numerically against floating rounding
            red[i] = i > 0 ? max(red[i - 1], Float(rVal)) : Float(rVal)
            green[i] = i > 0 ? max(green[i - 1], Float(gVal)) : Float(gVal)
            blue[i] = i > 0 ? max(blue[i - 1], Float(bVal)) : Float(bVal)
        }

        return GammaTable(red: red, green: green, blue: blue)
    }
}
