import XCTest
#if canImport(Metal)
import Metal
#endif
@testable import FlatpageCore

final class FlatpageCoreTests: XCTestCase {
    func testIdentityGammaTableAtNeutralConfig() {
        let table = GammaCurve.generate(config: .neutral, size: 256)
        XCTAssertEqual(table.size, 256)
        XCTAssertEqual(table.red.first ?? -1, 0.0, accuracy: 0.0001)
        XCTAssertEqual(table.green.first ?? -1, 0.0, accuracy: 0.0001)
        XCTAssertEqual(table.blue.first ?? -1, 0.0, accuracy: 0.0001)
        XCTAssertEqual(table.red.last ?? -1, 1.0, accuracy: 0.001)
        XCTAssertEqual(table.green.last ?? -1, 1.0, accuracy: 0.001)
        XCTAssertEqual(table.blue.last ?? -1, 1.0, accuracy: 0.001)

        for i in 0..<256 {
            let expected = Float(i) / 255.0
            XCTAssertEqual(table.red[i], expected, accuracy: 0.002)
            XCTAssertEqual(table.green[i], expected, accuracy: 0.002)
            XCTAssertEqual(table.blue[i], expected, accuracy: 0.002)
        }
    }

    func testAllPresetsProduceMonotonicBoundedLUTs() {
        for presetID in PaperPresetID.shippedPresets {
            let config = OpticalConfig.preset(presetID)
            let table = GammaCurve.generate(config: config, size: 256)
            XCTAssertEqual(table.size, 256)

            for i in 0..<256 {
                XCTAssertGreaterThanOrEqual(table.red[i], 0.0)
                XCTAssertLessThanOrEqual(table.red[i], 1.0)
                XCTAssertGreaterThanOrEqual(table.green[i], 0.0)
                XCTAssertLessThanOrEqual(table.green[i], 1.0)
                XCTAssertGreaterThanOrEqual(table.blue[i], 0.0)
                XCTAssertLessThanOrEqual(table.blue[i], 1.0)
                if i > 0 {
                    XCTAssertGreaterThanOrEqual(table.red[i], table.red[i - 1])
                    XCTAssertGreaterThanOrEqual(table.green[i], table.green[i - 1])
                    XCTAssertGreaterThanOrEqual(table.blue[i], table.blue[i - 1])
                }
            }

            // White cap respected
            XCTAssertLessThanOrEqual(table.red[255], Float(config.whiteCap) + 0.001)
            // Deep Red strips >95% of blue light
            if presetID == .deepRed {
                XCTAssertLessThan(table.blue[255], 0.02)
                XCTAssertLessThan(table.green[255], 0.06)
            }
        }
    }

    func testSoftwareBrightnessScalesOutputMonotonically() {
        var bright = OpticalConfig.preset(.cartaDay)
        bright.softwareBrightness = 1.0
        var dim = bright
        dim.softwareBrightness = 0.45

        let tBright = GammaCurve.generate(config: bright)
        let tDim = GammaCurve.generate(config: dim)
        XCTAssertLessThan(tDim.red[255], tBright.red[255] * 0.5)
        XCTAssertGreaterThan(tDim.red[255], tBright.red[255] * 0.4)
    }

    func testCircadianSchedulePeriods() {
        let schedule = CircadianSchedule(
            isEnabled: true,
            basis: .customHours,
            dayStartHour: 7,
            eveningStartHour: 18,
            nightStartHour: 22,
            dayPreset: .cartaDay,
            eveningPreset: .amber,
            nightPreset: .ember
        )
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        func makeDate(hour: Int) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: hour, minute: 15))!
        }

        XCTAssertEqual(schedule.currentPeriod(at: makeDate(hour: 10), calendar: cal), .day)
        XCTAssertEqual(schedule.activePreset(at: makeDate(hour: 10), calendar: cal), .cartaDay)

        XCTAssertEqual(schedule.currentPeriod(at: makeDate(hour: 19), calendar: cal), .evening)
        XCTAssertEqual(schedule.activePreset(at: makeDate(hour: 19), calendar: cal), .amber)

        XCTAssertEqual(schedule.currentPeriod(at: makeDate(hour: 23), calendar: cal), .night)
        XCTAssertEqual(schedule.activePreset(at: makeDate(hour: 23), calendar: cal), .ember)

        XCTAssertEqual(schedule.currentPeriod(at: makeDate(hour: 3), calendar: cal), .night)
    }

    func testSolarCalculationSanity() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let winter = cal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!
        let solar = CircadianSchedule.solarHours(date: winter, latitude: 40.7128, longitude: -74.0060, timeZone: cal.timeZone)
        XCTAssertGreaterThan(solar.sunrise, 6.5)
        XCTAssertLessThan(solar.sunrise, 8.0)
        XCTAssertGreaterThan(solar.sunset, 16.0)
        XCTAssertLessThan(solar.sunset, 17.5)
    }

    func testBlockedSiteMatchingIncludingSubdomains() {
        let rule = BlockedSiteRule(domain: "https://www.X.com/home")
        XCTAssertEqual(rule.normalizedDomain, "x.com")
        XCTAssertTrue(rule.matches(urlString: "https://x.com/explore"))
        XCTAssertTrue(rule.matches(urlString: "https://mobile.x.com/foo"))
        XCTAssertFalse(rule.matches(urlString: "https://notx.com"))
    }

    func testWindDownOvernightSchedule() {
        let wd = WindDownSchedule(isEnabled: true, startHour: 22, startMinute: 30, endHour: 7, endMinute: 0, warningMinutesBefore: 15)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let d2220 = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 22, minute: 20))!
        let d2300 = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 0))!
        let d0300 = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 3, minute: 0))!
        let d0900 = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 9, minute: 0))!

        XCTAssertFalse(wd.isActive(at: d2220, calendar: cal))
        XCTAssertEqual(wd.minutesUntilStart(at: d2220, calendar: cal), 10)
        XCTAssertTrue(wd.isActive(at: d2300, calendar: cal))
        XCTAssertTrue(wd.isActive(at: d0300, calendar: cal))
        XCTAssertFalse(wd.isActive(at: d0900, calendar: cal))
    }

    func testGalleryHas20PlusMasterpiecesAndAllTexturesExist() {
        XCTAssertGreaterThanOrEqual(ArtworkPiece.gallery.count, 20)
        XCTAssertEqual(PaperTextureKind.allCases.count, 10)
        XCTAssertEqual(DeskLampStyle.allCases.count, 7)
        XCTAssertFalse(PaperShaderSource.metalSource.isEmpty)
    }

    func testReaderTextCleaner() {
        let html = "<html><head><style>body{color:red}</style></head><body><h1>Solitude</h1><p>This is a &ldquo;delicious&rdquo; evening.</p><script>alert(1)</script></body></html>"
        let cleaned = ReaderTextCleaner.htmlToPlainParagraphs(html)
        XCTAssertTrue(cleaned.contains("Solitude"))
        XCTAssertTrue(cleaned.contains("“delicious”"))
        XCTAssertFalse(cleaned.contains("alert"))
        XCTAssertFalse(cleaned.contains("color:red"))
    }

    func testMetalShadersCompileOnSystemDevice() throws {
        #if canImport(Metal)
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let library = try device.makeLibrary(source: PaperShaderSource.metalSource, options: nil)
        XCTAssertNotNil(library.makeFunction(name: "flatpage_fullscreen_vertex"))
        XCTAssertNotNil(library.makeFunction(name: "flatpage_paper_fragment"))
        XCTAssertNotNil(library.makeFunction(name: "flatpage_art_fragment"))
        #endif
    }

    func testDayNightSmoothTwilightInterpolation() {
        let schedule = CircadianSchedule(
            isEnabled: true,
            mode: .automatic,
            basis: .customHours,
            dayStartHour: 7,
            eveningStartHour: 18,
            nightStartHour: 22,
            transitionMinutes: 30,
            enableLateNightStage: true
        )
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        func makeTime(_ h: Int, _ m: Int) -> Date {
            cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: h, minute: m))!
        }

        // Midday -> 0% night
        let mid = schedule.blendFactors(at: makeTime(13, 0), calendar: cal)
        XCTAssertEqual(mid.nightBlend, 0.0, accuracy: 0.001)

        // Halfway through 30-min evening ramp (18:15) -> 50% night
        let ramp = schedule.blendFactors(at: makeTime(18, 15), calendar: cal)
        XCTAssertEqual(ramp.nightBlend, 0.5, accuracy: 0.02)

        // Evening after ramp (19:30) -> 100% night shift, 0% late night
        let eve = schedule.blendFactors(at: makeTime(19, 30), calendar: cal)
        XCTAssertEqual(eve.nightBlend, 1.0, accuracy: 0.001)
        XCTAssertEqual(eve.lateNightBlend, 0.0, accuracy: 0.001)

        // Late night after ramp (23:00) -> 100% night + 100% late night
        let late = schedule.blendFactors(at: makeTime(23, 0), calendar: cal)
        XCTAssertEqual(late.nightBlend, 1.0, accuracy: 0.001)
        XCTAssertEqual(late.lateNightBlend, 1.0, accuracy: 0.001)

        // Interpolated optical config sits cleanly between day and night
        let dayCfg = OpticalConfig.preset(.cartaDay)
        let nightCfg = OpticalConfig.preset(.amber)
        let blended = OpticalConfig.interpolate(from: dayCfg, to: nightCfg, t: 0.5)
        XCTAssertLessThan(blended.warmthKelvin, dayCfg.warmthKelvin)
        XCTAssertGreaterThan(blended.warmthKelvin, nightCfg.warmthKelvin)
        XCTAssertLessThan(blended.whiteCap, dayCfg.whiteCap)
        XCTAssertGreaterThan(blended.whiteCap, nightCfg.whiteCap)
    }
}
