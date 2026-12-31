import Foundation

public enum CircadianPeriod: String, CaseIterable, Codable, Identifiable, Sendable {
    case day
    case evening
    case night

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .day: return "Day"
        case .evening: return "Evening"
        case .night: return "Night"
        }
    }
}

public enum ScheduleBasis: String, CaseIterable, Codable, Sendable {
    case customHours
    case sunriseSunset
}

public struct CircadianSchedule: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var basis: ScheduleBasis

    // Custom hour-of-day (0...23) and minute (0...59)
    public var dayStartHour: Int
    public var dayStartMinute: Int
    public var eveningStartHour: Int
    public var eveningStartMinute: Int
    public var nightStartHour: Int
    public var nightStartMinute: Int

    // Offline solar coordinates (defaults to New York; editable without location permissions)
    public var latitude: Double
    public var longitude: Double

    // Preset per period (Phos defaults: Paper by day, Amber evening, Ember night)
    public var dayPreset: PaperPresetID
    public var eveningPreset: PaperPresetID
    public var nightPreset: PaperPresetID

    public init(
        isEnabled: Bool = false,
        basis: ScheduleBasis = .customHours,
        dayStartHour: Int = 7,
        dayStartMinute: Int = 0,
        eveningStartHour: Int = 18,
        eveningStartMinute: Int = 0,
        nightStartHour: Int = 22,
        nightStartMinute: Int = 0,
        latitude: Double = 40.7128,
        longitude: Double = -74.0060,
        dayPreset: PaperPresetID = .cartaDay,
        eveningPreset: PaperPresetID = .amber,
        nightPreset: PaperPresetID = .ember
    ) {
        self.isEnabled = isEnabled
        self.basis = basis
        self.dayStartHour = min(max(dayStartHour, 0), 23)
        self.dayStartMinute = min(max(dayStartMinute, 0), 59)
        self.eveningStartHour = min(max(eveningStartHour, 0), 23)
        self.eveningStartMinute = min(max(eveningStartMinute, 0), 59)
        self.nightStartHour = min(max(nightStartHour, 0), 23)
        self.nightStartMinute = min(max(nightStartMinute, 0), 59)
        self.latitude = min(max(latitude, -66.0), 66.0)
        self.longitude = min(max(longitude, -180.0), 180.0)
        self.dayPreset = dayPreset
        self.eveningPreset = eveningPreset
        self.nightPreset = nightPreset
    }

    /// Computes approximate local sunrise and sunset hours (0...24) offline using NOAA solar equations.
    public static func solarHours(date: Date, latitude: Double, longitude: Double, timeZone: TimeZone = .current) -> (sunrise: Double, sunset: Double) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let dayOfYear = Double(cal.ordinality(of: .day, in: .year, for: date) ?? 172)
        let tzOffsetHours = Double(timeZone.secondsFromGMT(for: date)) / 3600.0

        // Fractional year in radians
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

    public func currentPeriod(at date: Date = Date(), calendar: Calendar = .current) -> CircadianPeriod {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let nowHours = Double(comps.hour ?? 12) + Double(comps.minute ?? 0) / 60.0

        let dayStart: Double
        let eveningStart: Double
        let nightStart: Double

        switch basis {
        case .customHours:
            dayStart = Double(dayStartHour) + Double(dayStartMinute) / 60.0
            eveningStart = Double(eveningStartHour) + Double(eveningStartMinute) / 60.0
            nightStart = Double(nightStartHour) + Double(nightStartMinute) / 60.0
        case .sunriseSunset:
            let solar = Self.solarHours(date: date, latitude: latitude, longitude: longitude, timeZone: calendar.timeZone)
            dayStart = solar.sunrise
            eveningStart = max(dayStart + 1.0, solar.sunset - 0.5)
            nightStart = min(23.75, solar.sunset + 2.5)
        }

        if nowHours >= dayStart && nowHours < eveningStart {
            return .day
        } else if nowHours >= eveningStart && nowHours < nightStart {
            return .evening
        } else {
            return .night
        }
    }

    public func activePreset(at date: Date = Date(), calendar: Calendar = .current) -> PaperPresetID {
        switch currentPeriod(at: date, calendar: calendar) {
        case .day: return dayPreset
        case .evening: return eveningPreset
        case .night: return nightPreset
        }
    }
}
