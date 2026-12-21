import BarometerService
import Foundation
import PressureHistory
import PressureUnits
import Testing
@testable import PressureTimelineModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole number of days since the reference date the
// buckets are aligned to, so the hours readings fall in are easy to see.
@Suite
struct ForecastTimelineTests {
    @Test func theForecastsLineStartsTheHourAfterTheWeathersLastPointAndStopsBeforeTheEnd() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(
            entries: [1_012.0, 1_011.0, 1_010.0].enumerated().map { hour, pressure in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: midnight + Double(hour) * 3_600,
                    source: .weather
                ))
            },
            source: .weather,
            unit: .hectopascals
        )
        let forecast = [1_010.5, 1_009.0, 1_008.0, 1_007.5, 1_007.0].enumerated().map { offset, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight + Double(offset + 2) * 3_600,
                source: .forecast
            )
        }
        // Now in the first hour, before the weather's last point, so that point decides the start.
        let now = midnight + 30 * 60
        let end = midnight + 6 * 3_600
        let expected = [
            PressureTimeline.Segment(points: [
                PressureTimeline.Point(time: midnight + 3 * 3_600, pressure: Measurement(value: 1_009.0, unit: .hectopascals)),
                PressureTimeline.Point(time: midnight + 4 * 3_600, pressure: Measurement(value: 1_008.0, unit: .hectopascals)),
                PressureTimeline.Point(time: midnight + 5 * 3_600, pressure: Measurement(value: 1_007.5, unit: .hectopascals))
            ])
        ]
        let expectedSource = PressureSource.forecast

        let sut = PressureTimeline(forecast: forecast, continuing: weather, after: now, through: end, unit: .hectopascals)

        #expect(sut.segments == expected)
        #expect(sut.source == expectedSource)
    }

    @Test func withNoWeatherTheForecastsLineHoldsEveryHourBeforeTheEnd() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(entries: [], source: .weather, unit: .hectopascals)
        let forecast = [1_010.5, 1_009.0].enumerated().map { hour, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .forecast
            )
        }
        let now = midnight - 30 * 60
        let end = midnight + 2 * 3_600
        let expectedTimes = [midnight, midnight + 3_600]

        let sut = PressureTimeline(forecast: forecast, continuing: weather, after: now, through: end, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.time) == expectedTimes)
    }

    @Test func readingsOfOtherSourcesAreNotOnTheForecastsLine() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(entries: [], source: .weather, unit: .hectopascals)
        let readings = [
            PressureReading(pressure: Measurement(value: 1_010.0, unit: .hectopascals), timestamp: midnight, source: .weather),
            PressureReading(pressure: Measurement(value: 1_009.0, unit: .hectopascals), timestamp: midnight + 3_600, source: .barometer)
        ]
        let now = midnight - 30 * 60
        let end = midnight + 6 * 3_600

        let sut = PressureTimeline(forecast: readings, continuing: weather, after: now, through: end, unit: .hectopascals)

        #expect(sut.segments.isEmpty)
    }

    @Test func theForecastsPressuresAreInTheUnitAskedFor() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(entries: [], source: .weather, unit: .hectopascals)
        let forecast = [PressureReading(pressure: Measurement(value: 1_000.0, unit: .hectopascals), timestamp: midnight, source: .forecast)]
        let now = midnight - 30 * 60
        let end = midnight + 3_600
        let expected = Measurement(value: 1_000.0, unit: UnitPressure.hectopascals).converted(to: .inchesOfMercury)

        let sut = PressureTimeline(forecast: forecast, continuing: weather, after: now, through: end, unit: .inchesOfMercury)

        let actual = try #require(sut.segments.first?.points.first?.pressure)
        #expect(abs(actual.value - expected.value) < 1e-9)
        #expect(actual.unit == expected.unit)
    }

    // The weather's line stops at 12:00 (the fill hasn't run since), now is 15:40, and the forecast
    // answers from 15:00: the hour holding now is the past's, so the line starts at 16:00.
    @Test func whenTheWeathersLineStopsHoursAgoTheForecastsLineStartsTheHourAfterNow() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(
            entries: [1_012.0, 1_011.0].enumerated().map { offset, pressure in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: midnight + Double(offset + 11) * 3_600,
                    source: .weather
                ))
            },
            source: .weather,
            unit: .hectopascals
        )
        let forecast = [1_010.0, 1_009.0, 1_008.0].enumerated().map { offset, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight + Double(offset + 15) * 3_600,
                source: .forecast
            )
        }
        let now = midnight + 15 * 3_600 + 40 * 60
        let end = midnight + 24 * 3_600
        let expectedTimes = [midnight + 16 * 3_600, midnight + 17 * 3_600]

        let sut = PressureTimeline(forecast: forecast, continuing: weather, after: now, through: end, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.time) == expectedTimes)
    }

    // Now exactly on the hour: that hour holds now, so the forecast starts the hour after.
    @Test func nowOnTheHourLeavesThatHourToThePast() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(entries: [], source: .weather, unit: .hectopascals)
        let forecast = [1_010.0, 1_009.0].enumerated().map { offset, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight + Double(offset) * 3_600,
                source: .forecast
            )
        }
        let now = midnight
        let end = midnight + 6 * 3_600
        let expectedTimes = [midnight + 3_600]

        let sut = PressureTimeline(forecast: forecast, continuing: weather, after: now, through: end, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.time) == expectedTimes)
    }

    // Just before the hour: the hour after it is the next one, not the one after that.
    @Test func nowJustBeforeTheHourStartsTheForecastAtThatHour() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(entries: [], source: .weather, unit: .hectopascals)
        let forecast = [1_010.0, 1_009.0].enumerated().map { offset, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight + Double(offset) * 3_600,
                source: .forecast
            )
        }
        let now = midnight - 1
        let end = midnight + 6 * 3_600
        let expectedTimes = [midnight, midnight + 3_600]

        let sut = PressureTimeline(forecast: forecast, continuing: weather, after: now, through: end, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.time) == expectedTimes)
    }
}
