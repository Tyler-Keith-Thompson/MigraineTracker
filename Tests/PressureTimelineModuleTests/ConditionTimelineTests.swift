import BarometerService
import Foundation
import PressureHistory
import PressureUnits
import Testing
@testable import PressureTimelineModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole number of days since the reference date the
// buckets are aligned to, so the buckets readings fall in are easy to see.
@Suite
struct ConditionTimelineTests {
    @Test func hourlyTemperaturesMakeOnePointAnHourInTheUnitAsked() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let celsius = [20.0, 25, 0, -40]
        let entries = celsius.enumerated().map { hour, temperature in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: temperature, unit: .celsius))
            ))
        }
        let expectedValues = [68.0, 77, 32, -40]
        let expectedTimes = (0 ..< 4).map { midnight.addingTimeInterval(Double($0) * 3_600) }
        let expectedWidth: TimeInterval = 3_600

        let sut = ConditionTimeline(entries: entries, condition: .temperature(.fahrenheit))

        let points = sut.segments.flatMap(\.points)
        #expect(sut.segments.count == 1)
        #expect(points.map(\.time) == expectedTimes)
        #expect(zip(points.map(\.value), expectedValues).allSatisfy { abs($0 - $1) < 1e-9 })
        #expect(sut.bucketWidth == expectedWidth)
    }

    @Test func hourlyHumiditiesMakeOnePointAnHourInPercent() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let humidities = [64.0, 70, 81]
        let entries = humidities.enumerated().map { hour, humidity in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: humidity)
            ))
        }
        let expected = [
            ConditionTimeline.Segment(points: humidities.enumerated().map { hour, humidity in
                ConditionTimeline.Point(time: midnight.addingTimeInterval(Double(hour) * 3_600), value: humidity)
            })
        ]

        let sut = ConditionTimeline(entries: entries, condition: .relativeHumidity)

        #expect(sut.segments == expected)
    }

    // An hour of no index at all, as a reading kept before the app asked about the air, breaks the
    // line; the other values the air carries don't make points of their own.
    @Test func hourlyAirQualityIndicesMakeOnePointAnHourBrokenWhereAnHourHasNone() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let airQuality: [AirQuality?] = [
            AirQuality(pm25: 15.1, usAirQualityIndex: 64),
            AirQuality(usAirQualityIndex: 56),
            nil,
            AirQuality(pm25: 9.9),
            AirQuality(usAirQualityIndex: 42)
        ]
        let entries = airQuality.enumerated().map { hour, air in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                airQuality: air
            ))
        }
        let expected = [
            ConditionTimeline.Segment(points: [
                ConditionTimeline.Point(time: midnight, value: 64),
                ConditionTimeline.Point(time: midnight.addingTimeInterval(3_600), value: 56)
            ]),
            ConditionTimeline.Segment(points: [ConditionTimeline.Point(time: midnight.addingTimeInterval(4 * 3_600), value: 42)])
        ]
        let expectedRange: ClosedRange<Double> = 42 ... 64

        let sut = ConditionTimeline(entries: entries, condition: .usAirQualityIndex)

        #expect(sut.segments == expected)
        #expect(sut.valueRange == expectedRange)
    }

    @Test func aBarometerReadingsAirQualityIndexDoesNotCount() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 840, unit: .hectopascals),
            timestamp: midnight,
            source: .barometer,
            airQuality: AirQuality(usAirQualityIndex: 50)
        ))]
        let expected: [ConditionTimeline.Segment] = []

        let sut = ConditionTimeline(entries: entries, condition: .usAirQualityIndex)

        #expect(sut.segments == expected)
    }

    @Test(arguments: [(0.0, true), (1_000, true), (-0.1, false), (1_000.1, false), (.nan, false), (.infinity, false)])
    func anAirQualityIndexOutsideZeroToAThousandIsDamaged(index: Double, counts: Bool) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather,
            airQuality: AirQuality(usAirQualityIndex: index)
        ))]
        let expected = counts ? 1 : 0

        let sut = ConditionTimeline(entries: entries, condition: .usAirQualityIndex)

        #expect(sut.segments.flatMap(\.points).count == expected)
    }

    // 00:10 and 00:50 share the hour from midnight.
    @Test func aBucketsPointIsTheMeanOfItsValuesAtTheBucketsStart() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [(600.0, 60.0), (3_000, 70)].map { offset, humidity in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(offset),
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: humidity)
            ))
        }
        let expected = [ConditionTimeline.Segment(points: [ConditionTimeline.Point(time: midnight, value: 65)])]

        let sut = ConditionTimeline(entries: entries, condition: .relativeHumidity)

        #expect(sut.segments == expected)
    }

    // 00:00 and 01:00, then nothing at 02:00, then 03:00.
    @Test func anHourWithNoValueBetweenTwoThatHaveOneEndsASegment() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0.0, 1, 3].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hour * 3_600),
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 50)
            ))
        }
        let expected = [[midnight, midnight + 3_600], [midnight + 3 * 3_600]]

        let sut = ConditionTimeline(entries: entries, condition: .relativeHumidity)

        #expect(sut.segments.map { $0.points.map(\.time) } == expected)
    }

    // An hour summed up holds the barometer's pressure alone, so it carries no condition.
    @Test func onlyTheWeatherSourcesReadingsWithTheConditionCount() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 840, unit: .hectopascals),
                timestamp: midnight,
                source: .barometer,
                conditions: WeatherConditions(temperature: Measurement(value: 30, unit: .celsius))
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + 3_600,
                source: .weather
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + 2 * 3_600,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 50)
            )),
            PressureHistoryEntry.hourly(HourlyPressure(
                start: midnight + 3 * 3_600,
                mean: Measurement(value: 1_013, unit: .hectopascals),
                minimum: Measurement(value: 1_013, unit: .hectopascals),
                maximum: Measurement(value: 1_013, unit: .hectopascals),
                count: 60,
                source: .weather,
                location: nil
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + 4 * 3_600,
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: 10, unit: .celsius))
            ))
        ]
        let expected = [ConditionTimeline.Segment(points: [ConditionTimeline.Point(time: midnight + 4 * 3_600, value: 10)])]

        let sut = ConditionTimeline(entries: entries, condition: .temperature(.celsius))

        #expect(sut.segments == expected)
    }

    // The bounds are in Celsius whatever the unit given: 211.9 °F is just under 100 °C and counts, 212.5 °F
    // just over and doesn't.
    @Test(arguments: [
        (Measurement(value: 100, unit: UnitTemperature.celsius), true),
        (Measurement(value: -100, unit: UnitTemperature.celsius), true),
        (Measurement(value: 100.1, unit: UnitTemperature.celsius), false),
        (Measurement(value: -100.1, unit: UnitTemperature.celsius), false),
        (Measurement(value: 211.9, unit: UnitTemperature.fahrenheit), true),
        (Measurement(value: 212.5, unit: UnitTemperature.fahrenheit), false),
        (Measurement(value: .nan, unit: UnitTemperature.celsius), false),
        (Measurement(value: .infinity, unit: UnitTemperature.celsius), false)
    ])
    func aTemperatureOutsideMinusAHundredToAHundredCelsiusIsDamaged(temperature: Measurement<UnitTemperature>, counts: Bool) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather,
            conditions: WeatherConditions(temperature: temperature)
        ))]
        let expected = counts ? 1 : 0

        let sut = ConditionTimeline(entries: entries, condition: .temperature(.fahrenheit))

        #expect(sut.segments.flatMap(\.points).count == expected)
    }

    @Test(arguments: [(0.0, true), (100, true), (-0.1, false), (100.1, false), (.nan, false)])
    func aHumidityOutsideZeroToAHundredPercentIsDamaged(humidity: Double, counts: Bool) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather,
            conditions: WeatherConditions(relativeHumidity: humidity)
        ))]
        let expected = counts ? 1 : 0

        let sut = ConditionTimeline(entries: entries, condition: .relativeHumidity)

        #expect(sut.segments.flatMap(\.points).count == expected)
    }

    @Test func withNoValueTheLineIsEmptyAnHourWideWithNoRange() {
        let entries: [PressureHistoryEntry] = []
        let expectedWidth: TimeInterval = 3_600

        let sut = ConditionTimeline(entries: entries, condition: .relativeHumidity)

        #expect(sut.segments.isEmpty)
        #expect(sut.bucketWidth == expectedWidth)
        #expect(sut.valueRange == nil)
    }

    @Test func oneValueIsOnePointWhoseRangeIsItself() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight + 1_800,
            source: .weather,
            conditions: WeatherConditions(relativeHumidity: 42)
        ))]
        let expected = [ConditionTimeline.Segment(points: [ConditionTimeline.Point(time: midnight, value: 42)])]
        let expectedRange = 42.0 ... 42.0

        let sut = ConditionTimeline(entries: entries, condition: .relativeHumidity)

        #expect(sut.segments == expected)
        #expect(sut.valueRange == expectedRange)
    }

    @Test func theRangeRunsFromTheLowestPointToTheHighest() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [55.0, 30, 90, 61].enumerated().map { hour, humidity in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: humidity)
            ))
        }
        let expected = 30.0 ... 90.0

        let sut = ConditionTimeline(entries: entries, condition: .relativeHumidity)

        #expect(sut.valueRange == expected)
    }

    // 30 days of hours are 720 buckets an hour wide, over 500, so both lines take two hours.
    @Test func aConditionsLineSharesItsBucketsWithTheWeathersPressureLine() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 720).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: 5, unit: .celsius), relativeHumidity: 50)
            ))
        }
        let expectedWidth: TimeInterval = 7_200
        let pressure = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)
        let expected = pressure.segments.map { $0.points.map(\.time) }

        let sut = ConditionTimeline(entries: entries, condition: .temperature(.celsius))

        #expect(sut.bucketWidth == expectedWidth)
        #expect(sut.segments.map { $0.points.map(\.time) } == expected)
    }

    // The fewest whole days that keep three years to 500 points: 1096 days over 500 is 3 days.
    @Test func pastTwelveHoursAPointTheWidthIsWholeDays() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0.0, 1_095 * 86_400].map { offset in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(offset),
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 50)
            ))
        }
        let expectedWidth: TimeInterval = 3 * 86_400

        let sut = ConditionTimeline(entries: entries, condition: .relativeHumidity)

        #expect(sut.bucketWidth == expectedWidth)
    }
}
