import BarometerService
import Foundation
import PressureHistory
import PressureUnits
import Testing
@testable import PressureTimelineModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole number of days since the reference date the
// buckets are aligned to. The weather holds the hours from midnight to 3 AM, the forecast the hours
// after, as the screen cuts it (PressureTimeline(forecast:continuing:after:through:unit:)).
@Suite
struct PressureMomentsForecastTests {
    @Test func theMomentsReachTheForecastsLastHour() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(
            entries: [1_012.0, 1_011.0, 1_010.0, 1_009.0].enumerated().map { hour, pressure in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: midnight + Double(hour) * 3_600,
                    source: .weather
                ))
            },
            source: .weather,
            unit: .hectopascals
        )
        let forecast = PressureTimeline(
            entries: [1_008.0, 1_006.5].enumerated().map { offset, pressure in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: midnight + Double(offset + 4) * 3_600,
                    source: .forecast
                ))
            },
            source: .forecast,
            unit: .hectopascals
        )
        let expectedSpan = DateInterval(start: midnight, end: midnight + 6 * 3_600)

        let sut = PressureMoments(timelines: [weather, forecast], migraines: [])

        #expect(sut.span == expectedSpan)
    }

    @Test func aMomentInTheForecastIsTheForecastsWithItsChangeFromTheWeatherThreeHoursBefore() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(
            entries: [1_012.0, 1_011.0, 1_010.0, 1_009.0].enumerated().map { hour, pressure in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: midnight + Double(hour) * 3_600,
                    source: .weather
                ))
            },
            source: .weather,
            unit: .hectopascals
        )
        let forecast = PressureTimeline(
            entries: [1_008.0, 1_006.5].enumerated().map { offset, pressure in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: midnight + Double(offset + 4) * 3_600,
                    source: .forecast
                ))
            },
            source: .forecast,
            unit: .hectopascals
        )
        let moments = PressureMoments(timelines: [weather, forecast], migraines: [])
        let expectedPressures = [nil, Measurement(value: 1_006.5, unit: UnitPressure.hectopascals)]
        let expectedChanges = [nil, Measurement(value: -3.5, unit: UnitPressure.hectopascals)]

        let actual = try #require(moments.moment(at: midnight + 5 * 3_600))

        #expect(actual.readings.map(\.pressure) == expectedPressures)
        #expect(actual.readings.map(\.threeHourChange) == expectedChanges)
        #expect(actual.isForecast)
    }

    @Test func aForecastsChangeReadsTheForecastThreeHoursBeforeWhereItHasOne() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(
            entries: [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: midnight,
                source: .weather
            ))],
            source: .weather,
            unit: .hectopascals
        )
        let forecast = PressureTimeline(
            entries: [1_010.0, 1_011.0, 1_012.0, 1_013.5].enumerated().map { offset, pressure in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: midnight + Double(offset + 1) * 3_600,
                    source: .forecast
                ))
            },
            source: .forecast,
            unit: .hectopascals
        )
        let moments = PressureMoments(timelines: [weather, forecast], migraines: [])
        let expectedChange = Measurement(value: 3.5, unit: UnitPressure.hectopascals)

        let actual = try #require(moments.moment(at: midnight + 4 * 3_600))

        #expect(actual.readings.last?.threeHourChange == expectedChange)
    }

    @Test func aForecastsChangeFromTheWeatherIsInTheForecastsUnit() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(
            entries: [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: midnight,
                source: .weather
            ))],
            source: .weather,
            unit: .hectopascals
        )
        let forecast = PressureTimeline(
            entries: [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010.0, unit: .hectopascals),
                timestamp: midnight + 3 * 3_600,
                source: .forecast
            ))],
            source: .forecast,
            unit: .inchesOfMercury
        )
        let moments = PressureMoments(timelines: [weather, forecast], migraines: [])
        let expected = Measurement(value: 10.0, unit: UnitPressure.hectopascals).converted(to: .inchesOfMercury)

        let moment = try #require(moments.moment(at: midnight + 3 * 3_600))

        let actual = try #require(moment.readings.last?.threeHourChange)
        #expect(actual.unit == expected.unit)
        #expect(abs(actual.value - expected.value) < 1e-9)
    }

    @Test func anotherLinesChangeIsNeverReadFromTheWeather() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(
            entries: [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: midnight,
                source: .weather
            ))],
            source: .weather,
            unit: .hectopascals
        )
        let barometer = PressureTimeline(
            entries: [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 990.0, unit: .hectopascals),
                timestamp: midnight + 3 * 3_600,
                source: .barometer
            ))],
            source: .barometer,
            unit: .hectopascals
        )
        let moments = PressureMoments(timelines: [weather, barometer], migraines: [])

        let actual = try #require(moments.moment(at: midnight + 3 * 3_600))

        #expect(actual.readings.last?.threeHourChange == nil)
        #expect(!actual.isForecast)
    }

    @Test func aMomentOfTheWeathersIsNotInTheForecast() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureTimeline(
            entries: [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: midnight,
                source: .weather
            ))],
            source: .weather,
            unit: .hectopascals
        )
        let forecast = PressureTimeline(
            entries: [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_001.0, unit: .hectopascals),
                timestamp: midnight + 3_600,
                source: .forecast
            ))],
            source: .forecast,
            unit: .hectopascals
        )
        let moments = PressureMoments(timelines: [weather, forecast], migraines: [])

        let actual = try #require(moments.moment(at: midnight))

        #expect(!actual.isForecast)
    }
}
