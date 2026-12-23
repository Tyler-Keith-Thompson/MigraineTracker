import BarometerService
import Foundation
import PressureTrend
import PressureUnits
import Testing
@testable import HomeFeature

// The newest weather reading is 1013.25 hPa at 2026-12-15T15:42Z, a Tuesday, so the curve's day
// starts Monday at 3:42 PM. Times are written in en_US (en_GB for the 24-hour clock) for UTC, with
// the narrow no-break space Foundation puts before AM and PM. Main actor, as the sparkline is a view.
@MainActor
@Suite
struct PressureCurveLabelsTests {
    @Test func aFallingForecastPutsNowOverTheLineAfterItsDotAndTheLowUnderItsPointInThePersonsUnit() throws {
        let now = Date(timeIntervalSince1970: 1_797_349_320)
        let latest = PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather)
        let weather = [
            PressureReading(
                pressure: Measurement(value: 1_020, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-24 * 3_600),
                source: .weather
            ),
            latest
        ]
        let low = now.addingTimeInterval(12 * 3_600)
        let forecast = [PressureReading(pressure: Measurement(value: 1_006.45, unit: .hectopascals), timestamp: low, source: .forecast)]
        let sparkline = try #require(PressureSparkline(weather: weather, latest: latest, forecast: forecast))
        let outlook = PressureOutlook.falling(PressureOutlook.Change(size: Measurement(value: 6.8, unit: .hectopascals), time: low))
        // 1006.45 hPa is 29.72 inHg.
        let expectedTexts = ["Mon 3:42\u{202F}PM", "Now", "Low 29.72 inHg at 3:42\u{202F}AM"]
        let expectedNow = CurveMark.Placement.at(PressureSparkline.Point(time: now, pressure: 1_013.25), .above, .trailing)

        let actual = PressureCurveLabels(
            sparkline,
            outlook: outlook,
            in: .inchesOfMercury,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.marks.map(\.text) == expectedTexts)
        #expect(actual.marks.first?.placement == .start)
        #expect(actual.marks.dropFirst().first?.placement == expectedNow)
        let actualLow = try #require(actual.marks.last)
        guard case .at(let point, .below, .centered) = actualLow.placement else {
            Issue.record("The low isn't centered under its point: \(actualLow.placement)")
            return
        }
        #expect(point.time == low)
        #expect(abs(point.pressure - 1_006.45) < 1e-9)
    }

    @Test func aRisingForecastPutsTheHighOverItsPointAndNowUnderTheLineSoTheyNeverMeet() throws {
        let now = Date(timeIntervalSince1970: 1_797_349_320)
        let latest = PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather)
        let weather = [
            PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-24 * 3_600),
                source: .weather
            ),
            latest
        ]
        let high = now.addingTimeInterval(6 * 3_600)
        let forecast = [PressureReading(pressure: Measurement(value: 1_017.25, unit: .hectopascals), timestamp: high, source: .forecast)]
        let sparkline = try #require(PressureSparkline(weather: weather, latest: latest, forecast: forecast))
        let outlook = PressureOutlook.rising(PressureOutlook.Change(size: Measurement(value: 4, unit: .hectopascals), time: high))
        let expectedTexts = ["Mon 15:42", "Now", "High 1017 hPa at 21:42"]
        let expectedNow = CurveMark.Placement.at(PressureSparkline.Point(time: now, pressure: 1_013.25), .below, .trailing)
        let expectedHigh = CurveMark.Placement.at(PressureSparkline.Point(time: high, pressure: 1_017.25), .above, .centered)

        let actual = PressureCurveLabels(
            sparkline,
            outlook: outlook,
            in: .hectopascals,
            locale: Locale(identifier: "en_GB"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.marks.map(\.text) == expectedTexts)
        #expect(actual.marks.dropFirst().first?.placement == expectedNow)
        #expect(actual.marks.last?.placement == expectedHigh)
    }

    @Test(arguments: [PressureOutlook?.none, .steady])
    func withNoTurnAheadOnlyTheStartAndNowAreMarked(outlook: PressureOutlook?) throws {
        let now = Date(timeIntervalSince1970: 1_797_349_320)
        let latest = PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather)
        let weather = [
            PressureReading(
                pressure: Measurement(value: 1_014, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-24 * 3_600),
                source: .weather
            ),
            latest
        ]
        let forecast = [
            PressureReading(
                pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                timestamp: now.addingTimeInterval(12 * 3_600),
                source: .forecast
            )
        ]
        let sparkline = try #require(PressureSparkline(weather: weather, latest: latest, forecast: forecast))
        let expected = [
            CurveMark(text: "Mon 3:42\u{202F}PM", placement: .start),
            CurveMark(text: "Now", placement: .at(PressureSparkline.Point(time: now, pressure: 1_013.25), .above, .trailing))
        ]

        let actual = PressureCurveLabels(
            sparkline,
            outlook: outlook,
            in: .inchesOfMercury,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.marks == expected)
    }

    // The line ends at the dot then, so the word goes before it, on the side the day didn't come from.
    @Test(arguments: [(1_020.0, CurveMark.Edge.below), (1_005.0, .above)])
    func withNoForecastNowGoesBeforeItsDotAwayFromTheWayTheDayCame(dayBefore: Double, expectedEdge: CurveMark.Edge) throws {
        let now = Date(timeIntervalSince1970: 1_797_349_320)
        let latest = PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather)
        let weather = [
            PressureReading(
                pressure: Measurement(value: dayBefore, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-24 * 3_600),
                source: .weather
            ),
            latest
        ]
        let sparkline = try #require(PressureSparkline(weather: weather, latest: latest, forecast: []))
        let expected = CurveMark.Placement.at(PressureSparkline.Point(time: now, pressure: 1_013.25), expectedEdge, .leading)

        let actual = PressureCurveLabels(
            sparkline,
            outlook: nil,
            in: .inchesOfMercury,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.marks.dropFirst().first?.placement == expected)
    }
}
