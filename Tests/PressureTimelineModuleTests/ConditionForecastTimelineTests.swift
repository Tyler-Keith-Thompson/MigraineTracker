import BarometerService
import Foundation
import PressureHistory
import PressureUnits
import Testing
@testable import PressureTimelineModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole number of days since the reference date the
// buckets are aligned to, so the hours readings fall in are easy to see.
@Suite
struct ConditionForecastTimelineTests {
    @Test func theForecastsTemperatureStartsTheHourAfterTheWeathersLastPointAndStopsBeforeTheEnd() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = ConditionTimeline(
            entries: [10.0, 11.0, 12.0].enumerated().map { hour, celsius in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight + Double(hour) * 3_600,
                    source: .weather,
                    conditions: WeatherConditions(temperature: Measurement(value: celsius, unit: .celsius))
                ))
            },
            condition: .temperature(.fahrenheit)
        )
        let forecast = [12.5, 15.0, 20.0, 25.0, 30.0].enumerated().map { offset, celsius in
            PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(offset + 2) * 3_600,
                source: .forecast,
                conditions: WeatherConditions(temperature: Measurement(value: celsius, unit: .celsius))
            )
        }
        // Now in the first hour, before the weather's last point, so that point decides the start.
        let now = midnight + 30 * 60
        let end = midnight + 6 * 3_600
        let expectedTimes = [midnight + 3 * 3_600, midnight + 4 * 3_600, midnight + 5 * 3_600]
        let expectedValues = [59.0, 68.0, 77.0]
        let expectedSource = PressureSource.forecast
        let expectedCondition = ConditionTimeline.Condition.temperature(.fahrenheit)

        let sut = ConditionTimeline(forecast: forecast, continuing: weather, after: now, through: end)

        let points = sut.segments.flatMap(\.points)
        #expect(sut.segments.count == 1)
        #expect(points.map(\.time) == expectedTimes)
        #expect(points.count == expectedValues.count)
        #expect(zip(points.map(\.value), expectedValues).allSatisfy { abs($0 - $1) < 1e-9 })
        #expect(sut.source == expectedSource)
        #expect(sut.condition == expectedCondition)
    }

    @Test func theWeathersLineFollowsTheWeatherSource() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 64)
            ))
        ]
        let expected = PressureSource.weather

        let sut = ConditionTimeline(entries: entries, condition: .relativeHumidity)

        #expect(sut.source == expected)
    }

    @Test func theForecastsAirQualityIndexFollowsTheAirItsReadingsCarry() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = ConditionTimeline(entries: [], condition: .usAirQualityIndex)
        let forecast = [42.0, 64.0].enumerated().map { hour, index in
            PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .forecast,
                airQuality: AirQuality(usAirQualityIndex: index)
            )
        }
        let now = midnight - 30 * 60
        let end = midnight + 6 * 3_600
        let expected = [
            ConditionTimeline.Segment(points: [
                ConditionTimeline.Point(time: midnight, value: 42),
                ConditionTimeline.Point(time: midnight + 3_600, value: 64)
            ])
        ]

        let sut = ConditionTimeline(forecast: forecast, continuing: weather, after: now, through: end)

        #expect(sut.segments == expected)
    }

    @Test func noForecastGivesAnEmptyLine() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = ConditionTimeline(entries: [], condition: .relativeHumidity)
        let forecast: [PressureReading] = []
        let now = midnight
        let end = midnight + 6 * 3_600

        let sut = ConditionTimeline(forecast: forecast, continuing: weather, after: now, through: end)

        #expect(sut.segments.isEmpty)
        #expect(sut.valueRange == nil)
        #expect(sut.source == .forecast)
    }

    // The forecast gives the pressure alone, so the humidity's line has nothing to draw.
    @Test func aForecastWithoutTheConditionGivesAnEmptyLine() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = ConditionTimeline(entries: [], condition: .relativeHumidity)
        let forecast = (0 ..< 3).map { hour in
            PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .forecast,
                conditions: WeatherConditions(temperature: Measurement(value: 4, unit: .celsius))
            )
        }
        let now = midnight - 30 * 60
        let end = midnight + 6 * 3_600

        let sut = ConditionTimeline(forecast: forecast, continuing: weather, after: now, through: end)

        #expect(sut.segments.isEmpty)
    }

    @Test func readingsOfOtherSourcesAreNotOnTheForecastsLine() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = ConditionTimeline(entries: [], condition: .relativeHumidity)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 64)
            ),
            PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + 3_600,
                source: .barometer,
                conditions: WeatherConditions(relativeHumidity: 70)
            )
        ]
        let now = midnight - 30 * 60
        let end = midnight + 6 * 3_600

        let sut = ConditionTimeline(forecast: readings, continuing: weather, after: now, through: end)

        #expect(sut.segments.isEmpty)
    }

    // An hour the forecast has no humidity for, between two it has, breaks the line.
    @Test func anHourWithoutTheConditionBreaksTheForecastsLine() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = ConditionTimeline(entries: [], condition: .relativeHumidity)
        let forecast = [64.0, nil, 70.0].enumerated().map { hour, humidity in
            PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .forecast,
                conditions: WeatherConditions(relativeHumidity: humidity)
            )
        }
        let now = midnight - 30 * 60
        let end = midnight + 6 * 3_600
        let expected = [
            ConditionTimeline.Segment(points: [ConditionTimeline.Point(time: midnight, value: 64)]),
            ConditionTimeline.Segment(points: [ConditionTimeline.Point(time: midnight + 2 * 3_600, value: 70)])
        ]

        let sut = ConditionTimeline(forecast: forecast, continuing: weather, after: now, through: end)

        #expect(sut.segments == expected)
    }

    // The weather's humidity stops at 12:00 (the fill hasn't run since), now is 15:40, and the
    // forecast answers from 15:00: the hour holding now is the past's, so the line starts at 16:00.
    @Test func whenTheWeathersLineStopsHoursAgoTheForecastsLineStartsTheHourAfterNow() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = ConditionTimeline(
            entries: [64.0, 66.0].enumerated().map { offset, humidity in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight + Double(offset + 11) * 3_600,
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: humidity)
                ))
            },
            condition: .relativeHumidity
        )
        let forecast = [70.0, 72.0, 74.0].enumerated().map { offset, humidity in
            PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(offset + 15) * 3_600,
                source: .forecast,
                conditions: WeatherConditions(relativeHumidity: humidity)
            )
        }
        let now = midnight + 15 * 3_600 + 40 * 60
        let end = midnight + 24 * 3_600
        let expectedTimes = [midnight + 16 * 3_600, midnight + 17 * 3_600]

        let sut = ConditionTimeline(forecast: forecast, continuing: weather, after: now, through: end)

        #expect(sut.segments.flatMap(\.points).map(\.time) == expectedTimes)
    }

    // Now exactly on the hour: that hour holds now, so the forecast starts the hour after.
    @Test func nowOnTheHourLeavesThatHourToThePast() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = ConditionTimeline(entries: [], condition: .relativeHumidity)
        let forecast = [64.0, 70.0].enumerated().map { hour, humidity in
            PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .forecast,
                conditions: WeatherConditions(relativeHumidity: humidity)
            )
        }
        let now = midnight
        let end = midnight + 6 * 3_600
        let expectedTimes = [midnight + 3_600]

        let sut = ConditionTimeline(forecast: forecast, continuing: weather, after: now, through: end)

        #expect(sut.segments.flatMap(\.points).map(\.time) == expectedTimes)
    }

    // Just before the hour: the hour after it is the next one, not the one after that.
    @Test func nowJustBeforeTheHourStartsTheForecastAtThatHour() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = ConditionTimeline(entries: [], condition: .relativeHumidity)
        let forecast = [64.0, 70.0].enumerated().map { hour, humidity in
            PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .forecast,
                conditions: WeatherConditions(relativeHumidity: humidity)
            )
        }
        let now = midnight - 1
        let end = midnight + 6 * 3_600
        let expectedTimes = [midnight, midnight + 3_600]

        let sut = ConditionTimeline(forecast: forecast, continuing: weather, after: now, through: end)

        #expect(sut.segments.flatMap(\.points).map(\.time) == expectedTimes)
    }

    // The weather's humidity stops at 01:00 though its pressure goes on: the humidity's forecast
    // continues the humidity's own line, from 02:00.
    @Test func eachConditionsForecastContinuesItsOwnLine() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = ConditionTimeline(
            entries: [64.0, 66.0, nil, nil].enumerated().map { hour, humidity in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight + Double(hour) * 3_600,
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: humidity)
                ))
            },
            condition: .relativeHumidity
        )
        let forecast = [70.0, 72.0, 74.0].enumerated().map { offset, humidity in
            PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(offset + 2) * 3_600,
                source: .forecast,
                conditions: WeatherConditions(relativeHumidity: humidity)
            )
        }
        let now = midnight + 30 * 60
        let end = midnight + 6 * 3_600
        let expectedTimes = [midnight + 2 * 3_600, midnight + 3 * 3_600, midnight + 4 * 3_600]

        let sut = ConditionTimeline(forecast: forecast, continuing: weather, after: now, through: end)

        #expect(sut.segments.flatMap(\.points).map(\.time) == expectedTimes)
    }

    @Test func aMomentWhereOnlyAConditionsForecastHasAValueIsInTheForecast() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weatherEntries = (0 ..< 2).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 64)
            ))
        }
        let weather = ConditionTimeline(entries: weatherEntries, condition: .relativeHumidity)
        let forecast = ConditionTimeline(
            forecast: [PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + 2 * 3_600,
                source: .forecast,
                conditions: WeatherConditions(relativeHumidity: 70)
            )],
            continuing: weather,
            after: midnight + 30 * 60,
            through: midnight + 6 * 3_600
        )
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: weatherEntries, source: .weather, unit: .hectopascals)],
            conditions: [weather, forecast],
            migraines: []
        )
        let expected = [
            PressureMoment.ConditionReading(condition: .relativeHumidity, source: .weather, value: nil),
            PressureMoment.ConditionReading(condition: .relativeHumidity, source: .forecast, value: 70)
        ]

        let actual = try #require(moments.moment(at: midnight + 2 * 3_600))

        #expect(actual.conditions == expected)
        #expect(actual.isForecast)
    }

    // The weather's moment: the forecast's humidity line has no value there.
    @Test func aMomentWhereTheConditionsForecastHasNoValueIsNotInTheForecast() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weatherEntries = (0 ..< 2).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 64)
            ))
        }
        let weather = ConditionTimeline(entries: weatherEntries, condition: .relativeHumidity)
        let forecast = ConditionTimeline(
            forecast: [PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + 2 * 3_600,
                source: .forecast,
                conditions: WeatherConditions(relativeHumidity: 70)
            )],
            continuing: weather,
            after: midnight + 30 * 60,
            through: midnight + 6 * 3_600
        )
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: weatherEntries, source: .weather, unit: .hectopascals)],
            conditions: [weather, forecast],
            migraines: []
        )

        let actual = try #require(moments.moment(at: midnight + 3_600))

        #expect(!actual.isForecast)
    }

    // The weather's humidity line with a value, and no forecast line at all: a weather condition's
    // value never makes a moment the forecast's.
    @Test func aWeatherConditionsValueDoesNotPutAMomentInTheForecast() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 64)
            ))
        ]
        let moments = PressureMoments(
            timelines: [],
            conditions: [ConditionTimeline(entries: entries, condition: .relativeHumidity)],
            migraines: []
        )

        let actual = try #require(moments.moment(at: midnight))

        #expect(!actual.isForecast)
    }
}
