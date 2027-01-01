import Foundation

public enum CircadianPeriod: String, CaseIterable, Codable, Identifiable, Sendable {
    case day
    case evening
    case night

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .day: return "Daytime"
        case .evening: return "Night Shift"
        case .night: return "Late Night"
        }
    }
}

public enum ScheduleBasis: String, CaseIterable, Codable, Sendable {
    case customHours
    case sunriseSunset
}

/// Top-level Day / Night Shift mode selector exposed directly in the Menu Bar.
public enum DayNightMode: String, CaseIterable, Codable, Sendable {
    case automatic // Follows sunrise/sunset or custom schedule with smooth twilight ramp
    case day       // Force Daytime profile
    case night     // Force Night Shift profile

    public var displayName: String {
        switch self {
        case .automatic: return "Auto"
        case .day: return "Day"
        case .night: return "Night"
        }
    }
}

public struct CircadianSchedule: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var mode: DayNightMode
    public var basis: ScheduleBasis

    // Custom hour-of-day (0...23) and minute (0...59)
    public var dayStartHour: Int
    public var dayStartMinute: Int
    public var eveningStartHour: Int
    public var eveningStartMinute: Int
    public var nightStartHour: Int
    public var nightStartMinute: Int

    // Smooth twilight transition ramp in minutes (0 = instant, 15/30/60 = gradual like Night Shift / f.lux)
    public var transitionMinutes: Int

    // Optional late-night deeper mode (e.g. after 10:30 PM -> Ember or Deep Red)
    public var enableLateNightStage: Bool

    // Offline solar coordinates (defaults inferred from system timezone; editable with zero location permission)
    public var latitude: Double
    public var longitude: Double

    // Preset per period (kept in sync with editable Daytime & Night Shift profiles)
    public var dayPreset: PaperPresetID
    public var eveningPreset: PaperPresetID
    public var nightPreset: PaperPresetID

    public init(
        isEnabled: Bool = true,
        mode: DayNightMode = .automatic,
        basis: ScheduleBasis = .sunriseSunset,
        dayStartHour: Int = 7,
        dayStartMinute: Int = 0,
        eveningStartHour: Int = 18,
        eveningStartMinute: Int = 0,
        nightStartHour: Int = 22,
        nightStartMinute: Int = 30,
        transitionMinutes: Int = 30,
        enableLateNightStage: Bool = true,
        latitude: Double = 40.7128,
        longitude: Double = -74.0060,
        dayPreset: PaperPresetID = .cartaDay,
        eveningPreset: PaperPresetID = .amber,
        nightPreset: PaperPresetID = .ember
    ) {
        self.isEnabled = isEnabled
        self.mode = mode
        self.basis = basis
        self.dayStartHour = min(max(dayStartHour, 0), 23)
        self.dayStartMinute = min(max(dayStartMinute, 0), 59)
        self.eveningStartHour = min(max(eveningStartHour, 0), 23)
        self.eveningStartMinute = min(max(eveningStartMinute, 0), 59)
        self.nightStartHour = min(max(nightStartHour, 0), 23)
        self.nightStartMinute = min(max(nightStartMinute, 0), 59)
        self.transitionMinutes = min(max(transitionMinutes, 0), 90)
        self.enableLateNightStage = enableLateNightStage
        self.latitude = min(max(latitude, -66.0), 66.0)
        self.longitude = min(max(longitude, -180.0), 180.0)
        self.dayPreset = dayPreset
        self.eveningPreset = eveningPreset
        self.nightPreset = nightPreset
    }

    // Backwards-compatible decoding for settings.json saved before Day/Night Shift fields were added
    enum CodingKeys: String, CodingKey {
        case isEnabled, mode, basis
        case dayStartHour, dayStartMinute, eveningStartHour, eveningStartMinute, nightStartHour, nightStartMinute
        case transitionMinutes, enableLateNightStage, latitude, longitude
        case dayPreset, eveningPreset, nightPreset
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let enabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.isEnabled = enabled
        self.mode = try c.decodeIfPresent(DayNightMode.self, forKey: .mode) ?? (enabled ? .automatic : .day)
        self.basis = try c.decodeIfPresent(ScheduleBasis.self, forKey: .basis) ?? .sunriseSunset
        self.dayStartHour = try c.decodeIfPresent(Int.self, forKey: .dayStartHour) ?? 7
        self.dayStartMinute = try c.decodeIfPresent(Int.self, forKey: .dayStartMinute) ?? 0
        self.eveningStartHour = try c.decodeIfPresent(Int.self, forKey: .eveningStartHour) ?? 18
        self.eveningStartMinute = try c.decodeIfPresent(Int.self, forKey: .eveningStartMinute) ?? 0
        self.nightStartHour = try c.decodeIfPresent(Int.self, forKey: .nightStartHour) ?? 22
        self.nightStartMinute = try c.decodeIfPresent(Int.self, forKey: .nightStartMinute) ?? 30
        self.transitionMinutes = try c.decodeIfPresent(Int.self, forKey: .transitionMinutes) ?? 30
        self.enableLateNightStage = try c.decodeIfPresent(Bool.self, forKey: .enableLateNightStage) ?? true
        self.latitude = try c.decodeIfPresent(Double.self, forKey: .latitude) ?? 40.7128
        self.longitude = try c.decodeIfPresent(Double.self, forKey: .longitude) ?? -74.0060
        self.dayPreset = try c.decodeIfPresent(PaperPresetID.self, forKey: .dayPreset) ?? .cartaDay
        self.eveningPreset = try c.decodeIfPresent(PaperPresetID.self, forKey: .eveningPreset) ?? .amber
        self.nightPreset = try c.decodeIfPresent(PaperPresetID.self, forKey: .nightPreset) ?? .ember
    }

    /// Infers reasonable approximate coordinates from the system GMT offset (zero location permissions).
    public static func defaultCoordinates(for timeZone: TimeZone = .current) -> (lat: Double, lon: Double) {
        let offsetHours = Double(timeZone.secondsFromGMT()) / 3600.0
        // Rough longitude from solar meridian (15 deg per hour) + temperate latitude default
        let lon = min(max(offsetHours * 15.0, -180.0), 180.0)
        return (40.0, lon)
    }

    /// Computes approximate local sunrise and sunset hours (0...24) offline using NOAA solar equations.
    public static func solarHours(date: Date, latitude: Double, longitude: Double, timeZone: TimeZone = .current) -> (sunrise: Double, sunset: Double) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let dayOfYear = Double(cal.ordinality(of: .day, in: .year, for: date) ?? 172)
        let tzOffsetHours = Double(timeZone.secondsFromGMT(for: date)) / 3600.0

        let gamma = (2.0 * Double.pi / 365.0) * (dayOfYear - 1.0)
        let eqTime = 229.18 * (
            0.000075
            + 0.001868 * cos(gamma)
            - 0.032077 * sin(gamma)
            - 0.014615 * cos(2 * gamma)
            - 0.040849 * sin(2 * gamma)
        )
        let decl = 0.006918
            - 0.399912 * cos(gamma)
            + 0.070257 * sin(gamma)
            - 0.006758 * cos(2 * gamma)
            + 0.000907 * sin(2 * gamma)
            - 0.002697 * cos(3 * gamma)
            + 0.00148 * sin(3 * gamma)

        let latRad = latitude * Double.pi / 180.0
        let zenithRad = 90.833 * Double.pi / 180.0
        let cosHA = (cos(zenithRad) / (cos(latRad) * cos(decl))) - tan(latRad) * tan(decl)
        let clampedCosHA = min(max(cosHA, -0.999), 0.999)
        let haDeg = acos(clampedCosHA) * 180.0 / Double.pi

        let sunriseMinutesUTC = 720.0 - 4.0 * (longitude + haDeg) - eqTime
        let sunsetMinutesUTC = 720.0 - 4.0 * (longitude - haDeg) - eqTime

        let sunriseLocal = (sunriseMinutesUTC / 60.0 + tzOffsetHours).truncatingRemainder(dividingBy: 24.0)
        let sunsetLocal = (sunsetMinutesUTC / 60.0 + tzOffsetHours).truncatingRemainder(dividingBy: 24.0)

        let normSunrise = sunriseLocal < 0 ? sunriseLocal + 24.0 : sunriseLocal
        let normSunset = sunsetLocal < 0 ? sunsetLocal + 24.0 : sunsetLocal
        return (normSunrise, normSunset)
    }

    /// Resolves local schedule boundaries in hours (0...24).
    public func boundaryHours(at date: Date = Date(), calendar: Calendar = .current) -> (dayStart: Double, eveningStart: Double, nightStart: Double) {
        switch basis {
        case .customHours:
            let d = Double(dayStartHour) + Double(dayStartMinute) / 60.0
            let e = Double(eveningStartHour) + Double(eveningStartMinute) / 60.0
            let n = Double(nightStartHour) + Double(nightStartMinute) / 60.0
            return (d, e, n)
        case .sunriseSunset:
            let solar = Self.solarHours(date: date, latitude: latitude, longitude: longitude, timeZone: calendar.timeZone)
            let d = solar.sunrise
            let e = max(d + 1.0, solar.sunset - 0.25) // Begins warming 15 min before sunset
            let customLate = Double(nightStartHour) + Double(nightStartMinute) / 60.0
            let n = max(e + 1.0, min(23.75, customLate))
            return (d, e, n)
        }
    }

    public func currentPeriod(at date: Date = Date(), calendar: Calendar = .current) -> CircadianPeriod {
        switch mode {
        case .day:
            return .day
        case .night:
            return .evening
        case .automatic:
            let comps = calendar.dateComponents([.hour, .minute], from: date)
            let nowHours = Double(comps.hour ?? 12) + Double(comps.minute ?? 0) / 60.0
            let b = boundaryHours(at: date, calendar: calendar)
            if nowHours >= b.dayStart && nowHours < b.eveningStart {
                return .day
            } else if !enableLateNightStage || (nowHours >= b.eveningStart && nowHours < b.nightStart) {
                return .evening
            } else {
                return .night
            }
        }
    }

    /// Returns smooth blend weights: `nightBlend` (0 = full Daytime, 1 = full Night Shift) and `lateNightBlend` (0 = Night Shift, 1 = Late Night).
    public func blendFactors(at date: Date = Date(), calendar: Calendar = .current) -> (nightBlend: Double, lateNightBlend: Double) {
        switch mode {
        case .day:
            return (0.0, 0.0)
        case .night:
            return (1.0, 0.0)
        case .automatic:
            let comps = calendar.dateComponents([.hour, .minute], from: date)
            let nowHours = Double(comps.hour ?? 12) + Double(comps.minute ?? 0) / 60.0
            let b = boundaryHours(at: date, calendar: calendar)
            let rampHours = Double(transitionMinutes) / 60.0

            let nightBlend: Double
            if rampHours <= 0.001 {
                nightBlend = (nowHours >= b.dayStart && nowHours < b.eveningStart) ? 0.0 : 1.0
            } else if nowHours >= b.dayStart && nowHours < b.dayStart + rampHours {
                // Smooth sunrise fade out of Night Shift back to Daytime
                let t = (nowHours - b.dayStart) / rampHours
                nightBlend = max(0.0, min(1.0, 1.0 - smoothstep(t)))
            } else if nowHours >= b.dayStart + rampHours && nowHours < b.eveningStart {
                nightBlend = 0.0
            } else if nowHours >= b.eveningStart && nowHours < b.eveningStart + rampHours {
                // Smooth sunset fade into Night Shift
                let t = (nowHours - b.eveningStart) / rampHours
                nightBlend = max(0.0, min(1.0, smoothstep(t)))
            } else {
                nightBlend = 1.0
            }

            let lateBlend: Double
            if !enableLateNightStage || nightBlend < 0.99 {
                lateBlend = 0.0
            } else if nowHours >= b.eveningStart && nowHours < b.nightStart {
                lateBlend = 0.0
            } else if rampHours > 0.001 && nowHours >= b.nightStart && nowHours < b.nightStart + rampHours {
                let t = (nowHours - b.nightStart) / rampHours
                lateBlend = max(0.0, min(1.0, smoothstep(t)))
            } else if nowHours >= b.nightStart || nowHours < b.dayStart {
                lateBlend = 1.0
            } else {
                lateBlend = 0.0
            }

            return (nightBlend, lateBlend)
        }
    }

    public func activePreset(at date: Date = Date(), calendar: Calendar = .current) -> PaperPresetID {
        switch currentPeriod(at: date, calendar: calendar) {
        case .day: return dayPreset
        case .evening: return eveningPreset
        case .night: return nightPreset
        }
    }

    /// Formats a fractional hour (`16.67`) into a concise clock label (`4:40 PM`).
    public static func formatClockHour(_ hourValue: Double) -> String {
        let totalMinutes = Int(round(hourValue * 60.0)) % 1440
        let h24 = (totalMinutes / 60 + 24) % 24
        let mins = (totalMinutes % 60 + 60) % 60
        let period = h24 >= 12 ? "PM" : "AM"
        let h12 = h24 % 12 == 0 ? 12 : h24 % 12
        return String(format: "%d:%02d %@", h12, mins, period)
    }

    private func smoothstep(_ x: Double) -> Double {
        let t = max(0.0, min(1.0, x))
        return t * t * (3.0 - 2.0 * t)
    }
}

public extension OpticalConfig {
    /// Smoothly interpolates between two `OpticalConfig` profiles (e.g., Daytime -> Night Shift during twilight).
    static func interpolate(from a: OpticalConfig, to b: OpticalConfig, t rawT: Double) -> OpticalConfig {
        let t = max(0.0, min(1.0, rawT))
        if t <= 0.001 { return a }
        if t >= 0.999 { return b }

        func lerp(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }

        var out = t < 0.5 ? a : b
        out.presetID = t < 0.5 ? a.presetID : b.presetID
        out.whiteCap = lerp(a.whiteCap, b.whiteCap)
        out.blackFloor = lerp(a.blackFloor, b.blackFloor)
        out.saturation = lerp(a.saturation, b.saturation)
        out.warmthKelvin = lerp(a.warmthKelvin, b.warmthKelvin)
        out.redOnlyMode = (t >= 0.75) ? b.redOnlyMode : a.redOnlyMode
        out.matteStrength = lerp(a.matteStrength, b.matteStrength)
        out.softwareBrightness = lerp(a.softwareBrightness, b.softwareBrightness)
        out.lightProfile.opacity = lerp(a.lightProfile.opacity, b.lightProfile.opacity)
        out.darkProfile.opacity = lerp(a.darkProfile.opacity, b.darkProfile.opacity)
        out.deskLampIntensity = lerp(a.deskLampIntensity, b.deskLampIntensity)
        return out
    }

    /// Applies the relative warmth/white-cap/brightness shift from `dayRef` -> `targetPhase` onto a custom monitor calibration
    /// so per-monitor differences (e.g., MSI vs Dell vs Built-in) are preserved during Night Shift!
    static func applyingPhaseShift(to monitorBase: OpticalConfig, from dayRef: OpticalConfig, to targetPhase: OpticalConfig) -> OpticalConfig {
        var out = monitorBase
        let whiteRatio = targetPhase.whiteCap / max(dayRef.whiteCap, 0.35)
        let brightRatio = targetPhase.softwareBrightness / max(dayRef.softwareBrightness, 0.15)
        let kelvinDelta = targetPhase.warmthKelvin - dayRef.warmthKelvin
        let floorDelta = targetPhase.blackFloor - dayRef.blackFloor
        let satRatio = dayRef.saturation > 0.01 ? (targetPhase.saturation / dayRef.saturation) : 1.0

        out.whiteCap = min(max(monitorBase.whiteCap * whiteRatio, 0.35), 1.0)
        out.softwareBrightness = min(max(monitorBase.softwareBrightness * brightRatio, 0.15), 1.0)
        out.warmthKelvin = min(max(monitorBase.warmthKelvin + kelvinDelta, 1400), 6500)
        out.blackFloor = min(max(monitorBase.blackFloor + floorDelta, 0.0), 0.14)
        out.saturation = min(max(monitorBase.saturation * satRatio, 0.0), 1.0)
        out.redOnlyMode = monitorBase.redOnlyMode || targetPhase.redOnlyMode
        if targetPhase.deskLamp != .off && monitorBase.deskLamp == .off {
            out.deskLamp = targetPhase.deskLamp
            out.deskLampIntensity = targetPhase.deskLampIntensity
        }
        return out
    }
}
