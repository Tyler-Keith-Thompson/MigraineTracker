import BarometerService
import Foundation
import PressureHistory
import Testing
@testable import TrainingSetModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole hour since 1970. Values are written in
// quarters, so every change and total between them is exact in a double.
@Suite
struct TrainingSetConditionsTests {
    // A reading every hour from 0 to 24 but 20, the temperature half the hour in °C and the
    // precipitation a quarter of it in mm. At 24 the 3-hour total is hours 22 to 24, and the 6-hour
    // one would need hour 20. At 23 the 3-hour change would need hour 20. At 19 the totals reach back
    // over hours that all have one, but the 24-hour one would need hours before 0.
    @Test func aHistoryWithConditionsGivesTheHandWorkedConditionFeatures() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ... 24).filter { $0 != 20 }.map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(
                    temperature: Measurement(value: Double(hour) * 0.5, unit: .celsius),
                    precipitation: Measurement(value: Double(hour) * 0.25, unit: .millimeters)
                )
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(25 * 3_600)
        let expected: [Int: TrainingExample.WeatherConditionsFeatures] = [
            19: .init(
                temperature: .init(level: 9.5, threeHourChange: 1.5, sixHourChange: 3, twelveHourChange: 6, twentyFourHourChange: nil),
                precipitation: .init(lastHour: 4.75, threeHourTotal: 13.5, sixHourTotal: 24.75, twelveHourTotal: 40.5, twentyFourHourTotal: nil)
            ),
            23: .init(
                temperature: .init(level: 11.5, threeHourChange: nil, sixHourChange: 3, twelveHourChange: 6, twentyFourHourChange: nil),
                precipitation: .init(lastHour: 5.75, threeHourTotal: 16.5, sixHourTotal: nil, twelveHourTotal: nil, twentyFourHourTotal: nil)
            ),
            24: .init(
                temperature: .init(level: 12, threeHourChange: 1.5, sixHourChange: 3, twelveHourChange: 6, twentyFourHourChange: 12),
                precipitation: .init(lastHour: 6, threeHourTotal: 17.25, sixHourTotal: nil, twelveHourTotal: nil, twentyFourHourTotal: nil)
            )
        ]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = Dictionary(uniqueKeysWithValues: sut.examples.map { (Int($0.hour.timeIntervalSince(midnight) / 3_600), $0.features.conditions) })
        for hour in expected.keys.sorted() {
            #expect(actual[hour] == expected[hour], "hour \(hour)")
        }
    }

    @Test func eachConditionLooksBackItsOwnNumberOfHours() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let humidity: [(hour: Double, percent: Double)] = [(-24, 40), (-12, 45.5), (-6, 50), (-3, 52.25), (0, 60)]
        let entries = humidity.map { hour, percent in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hour * 3_600),
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: percent)
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = TrainingExample.ConditionFeatures(
            level: 60,
            threeHourChange: 7.75,
            sixHourChange: 10,
            twelveHourChange: 14.5,
            twentyFourHourChange: 20
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.conditions.relativeHumidity)
        #expect(actual == expected)
    }

    // Each condition rises by its own number over the three hours, its value at midnight twice its
    // value three hours before, so no two conditions' changes are alike.
    @Test func everyConditionHasFeaturesOfItsOwn() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func reading(at hour: Double, times factor: Double) -> PressureHistoryEntry {
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hour * 3_600),
                source: .weather,
                conditions: WeatherConditions(
                    temperature: Measurement(value: 1 * factor, unit: .celsius),
                    relativeHumidity: 2 * factor,
                    dewPoint: Measurement(value: 3 * factor, unit: .celsius),
                    apparentTemperature: Measurement(value: 4 * factor, unit: .celsius),
                    windSpeed: Measurement(value: 5 * factor, unit: .kilometersPerHour),
                    windGusts: Measurement(value: 6 * factor, unit: .kilometersPerHour),
                    precipitation: Measurement(value: 7 * factor, unit: .millimeters),
                    cloudCover: 8 * factor
                )
            ))
        }
        let entries = [reading(at: -3, times: 1), reading(at: -2, times: 1.25), reading(at: -1, times: 1.5), reading(at: 0, times: 2)]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        func condition(_ base: Double) -> TrainingExample.ConditionFeatures {
            TrainingExample.ConditionFeatures(
                level: 2 * base,
                threeHourChange: base,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            )
        }
        let expected = TrainingExample.WeatherConditionsFeatures(
            temperature: condition(1),
            dewPoint: condition(3),
            apparentTemperature: condition(4),
            relativeHumidity: condition(2),
            cloudCover: condition(8),
            windSpeed: condition(5),
            windGusts: condition(6),
            precipitation: .init(lastHour: 14, threeHourTotal: 33.25, sixHourTotal: nil, twelveHourTotal: nil, twentyFourHourTotal: nil)
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.conditions)
        #expect(actual == expected)
    }

    // From three hours before: 41 °F to 50 °F is a rise of 5 °C; 278.15 K to 283.15 K is 5 °C; 0 to
    // 10 m/s is 36 km/h; 0 to 20 knots is 37.04 km/h; a tenth of an inch is 2.54 mm. Foundation's
    // coefficients for speed are rounded to six places, so the values are held to a thousandth.
    @Test func conditionsAreInFixedUnitsWhateverTheirUnit() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func reading(hoursFromMidnight hours: Double, fahrenheit: Double, kelvin: Double, speed: Double, inches: Double) -> PressureHistoryEntry {
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hours * 3_600),
                source: .weather,
                conditions: WeatherConditions(
                    temperature: Measurement(value: fahrenheit, unit: .fahrenheit),
                    dewPoint: Measurement(value: kelvin, unit: .kelvin),
                    apparentTemperature: Measurement(value: fahrenheit, unit: .fahrenheit),
                    windSpeed: Measurement(value: speed / 2, unit: .metersPerSecond),
                    windGusts: Measurement(value: speed, unit: .knots),
                    precipitation: Measurement(value: inches, unit: .inches)
                )
            ))
        }
        let entries = [
            reading(hoursFromMidnight: -3, fahrenheit: 41, kelvin: 278.15, speed: 0, inches: 0),
            reading(hoursFromMidnight: 0, fahrenheit: 50, kelvin: 283.15, speed: 20, inches: 0.1)
        ]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = [5, 5, 5, 36, 37.04, 2.54]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let conditions = try #require(sut.examples.first?.features.conditions)
        let actual = [
            conditions.temperature?.threeHourChange, conditions.dewPoint?.threeHourChange, conditions.apparentTemperature?.threeHourChange,
            conditions.windSpeed?.threeHourChange, conditions.windGusts?.threeHourChange, conditions.precipitation?.lastHour
        ].map { $0 ?? .nan }
        #expect(zip(actual, expected).allSatisfy { abs($0 - $1) < 1e-3 }, "\(actual)")
    }

    @Test func aHistoryWithoutConditionsGivesEveryConditionMissing() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = TrainingExample.WeatherConditionsFeatures()

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.conditions)
        #expect(actual == expected)
    }

    // Read as numbers rather than against features made with the same initializer, which would carry
    // the same level whatever it held.
    @Test func eachConditionCarriesItsValueAtTheHour() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather,
            conditions: WeatherConditions(temperature: Measurement(value: 12, unit: .celsius), relativeHumidity: 60)
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expectedTemperature = 12.0
        let expectedHumidity = 60.0

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.conditions)
        #expect(actual.temperature?.level == expectedTemperature)
        #expect(actual.relativeHumidity?.level == expectedHumidity)
    }

    @Test func oneReadingGivesItsConditionsWithNoChangesOrTotals() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather,
            conditions: WeatherConditions(cloudCover: 75)
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = TrainingExample.WeatherConditionsFeatures(
            cloudCover: .init(level: 75, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil)
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.conditions)
        #expect(actual == expected)
    }

    // A dry hour is 0 mm and counts; an hour with no value is missing and leaves its totals missing.
    @Test func aTotalOverAnHourWithoutAValueIsMissingNotDry() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let precipitation: [(hour: Double, millimeters: Double?)] = [(-2, 0), (-1, nil), (0, 1.5)]
        let entries = precipitation.map { hour, millimeters in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hour * 3_600),
                source: .weather,
                conditions: WeatherConditions(
                    temperature: Measurement(value: 5, unit: .celsius),
                    precipitation: millimeters.map { Measurement(value: $0, unit: .millimeters) }
                )
            ))
        }
        let hours = midnight.addingTimeInterval(-2 * 3_600) ..< midnight.addingTimeInterval(3_600)
        let expected: [TrainingExample.PrecipitationFeatures?] = [
            .init(lastHour: 0, threeHourTotal: nil, sixHourTotal: nil, twelveHourTotal: nil, twentyFourHourTotal: nil),
            nil,
            .init(lastHour: 1.5, threeHourTotal: nil, sixHourTotal: nil, twelveHourTotal: nil, twentyFourHourTotal: nil)
        ]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.conditions.precipitation)
        #expect(actual == expected)
    }

    // A quarter of a millimeter every hour of the day: each total is a quarter for each of its hours,
    // and the 24-hour one reaches back to the reading 23 hours before, the first of the day.
    @Test func eachTotalSumsItsOwnNumberOfHours() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (-23 ... 0).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(precipitation: Measurement(value: 0.25, unit: .millimeters))
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = TrainingExample.PrecipitationFeatures(
            lastHour: 0.25,
            threeHourTotal: 0.75,
            sixHourTotal: 1.5,
            twelveHourTotal: 3,
            twentyFourHourTotal: 6
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.conditions.precipitation)
        #expect(actual == expected)
    }

    // Humidity of 20% three hours before: a value that counts shows as its rise from it.
    @Test func aConditionCountsUpToHalfAnHourBeforeTheHourAndNeverAfter() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let pressure = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))
        func humidity(_ percent: Double, secondsFromTheHour offset: Double) -> PressureHistoryEntry {
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(offset),
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: percent)
            ))
        }
        let before = humidity(20, secondsFromTheHour: -3 * 3_600)
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected: [Double?] = [10, nil, nil]

        let actual = try [
            [before, pressure, humidity(30, secondsFromTheHour: -1_800)],
            [before, pressure, humidity(31, secondsFromTheHour: -1_801)],
            [before, pressure, humidity(32, secondsFromTheHour: 1)]
        ].map { entries in
            try TrainingSet(entries: entries, migraineStarts: [], hours: hours).examples.first?.features.conditions.relativeHumidity?.threeHourChange
        }

        #expect(actual == expected)
    }

    // A weather reading kept before the app asked for the conditions can share its moment with one
    // that has them: the one with them gives the condition, whichever comes first. Of two with a
    // value, the lower counts. The temperature was 0 °C three hours before, so its change is the
    // value that counted.
    @Test func ofReadingsTakenAtOneMomentAnyWithTheConditionGivesItAndTheLowestCounts() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func reading(temperature: Double?, hoursFromMidnight hours: Double = 0) -> PressureHistoryEntry {
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hours * 3_600),
                source: .weather,
                conditions: temperature.map { WeatherConditions(temperature: Measurement(value: $0, unit: .celsius)) }
            ))
        }
        let before = reading(temperature: 0, hoursFromMidnight: -3)
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected: [Double?] = [7.5, 7.5, 2.25, 2.25]

        let actual = try [
            [before, reading(temperature: nil), reading(temperature: 7.5)],
            [before, reading(temperature: 7.5), reading(temperature: nil)],
            [before, reading(temperature: 7.5), reading(temperature: 2.25)],
            [before, reading(temperature: 2.25), reading(temperature: 7.5)]
        ].map { entries in
            try TrainingSet(entries: entries, migraineStarts: [], hours: hours).examples.first?.features.conditions.temperature?.threeHourChange
        }

        #expect(actual == expected)
    }

    @Test func aBarometerReadingsConditionsDoNotCount() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight,
                source: .weather
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000, unit: .hectopascals),
                timestamp: midnight,
                source: .barometer,
                conditions: WeatherConditions(cloudCover: 50)
            ))
        ]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = TrainingExample.WeatherConditionsFeatures()

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.conditions)
        #expect(actual == expected)
    }

    // The hour before has conditions but a damaged pressure: it gives no example of its own, and its
    // conditions still count for the changes after it.
    @Test func conditionsCountWithoutTheirReadingsPressure() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [(-3.0, Double.nan, 12.0), (0, 1_013, 9.5)].map { hour, pressure, celsius in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hour * 3_600),
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: celsius, unit: .celsius))
            ))
        }
        let hours = midnight.addingTimeInterval(-3 * 3_600) ..< midnight.addingTimeInterval(3_600)
        let expected = [TrainingExample.ConditionFeatures(
            level: 9.5,
            threeHourChange: -2.5,
            sixHourChange: nil,
            twelveHourChange: nil,
            twentyFourHourChange: nil
        )]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.conditions.temperature)
        #expect(actual == expected)
    }

    // Each first value is the edge of what counts and each second just past it, or not a number.
    @Test(arguments: [
        (
            WeatherConditions(temperature: Measurement(value: 100, unit: .celsius)),
            WeatherConditions(temperature: Measurement(value: 100.25, unit: .celsius))
        ),
        (
            WeatherConditions(temperature: Measurement(value: -100, unit: .celsius)),
            WeatherConditions(temperature: Measurement(value: -100.25, unit: .celsius))
        ),
        (
            WeatherConditions(dewPoint: Measurement(value: -100, unit: .celsius)),
            WeatherConditions(dewPoint: Measurement(value: .nan, unit: .celsius))
        ),
        (
            WeatherConditions(apparentTemperature: Measurement(value: 100, unit: .celsius)),
            WeatherConditions(apparentTemperature: Measurement(value: .infinity, unit: .celsius))
        ),
        (
            WeatherConditions(relativeHumidity: 0),
            WeatherConditions(relativeHumidity: -0.25)
        ),
        (
            WeatherConditions(relativeHumidity: 100),
            WeatherConditions(relativeHumidity: 100.25)
        ),
        (
            WeatherConditions(cloudCover: 100),
            WeatherConditions(cloudCover: .nan)
        ),
        (
            WeatherConditions(cloudCover: 0),
            WeatherConditions(cloudCover: -0.25)
        ),
        (
            WeatherConditions(windSpeed: Measurement(value: 0, unit: .kilometersPerHour)),
            WeatherConditions(windSpeed: Measurement(value: -0.25, unit: .kilometersPerHour))
        ),
        (
            WeatherConditions(windSpeed: Measurement(value: 500, unit: .kilometersPerHour)),
            WeatherConditions(windSpeed: Measurement(value: 500.25, unit: .kilometersPerHour))
        ),
        (
            WeatherConditions(windGusts: Measurement(value: 500, unit: .kilometersPerHour)),
            WeatherConditions(windGusts: Measurement(value: 500.25, unit: .kilometersPerHour))
        ),
        (
            WeatherConditions(windGusts: Measurement(value: 0, unit: .kilometersPerHour)),
            WeatherConditions(windGusts: Measurement(value: -0.25, unit: .kilometersPerHour))
        ),
        (
            WeatherConditions(precipitation: Measurement(value: 0, unit: .millimeters)),
            WeatherConditions(precipitation: Measurement(value: -0.25, unit: .millimeters))
        ),
        (
            WeatherConditions(precipitation: Measurement(value: 500, unit: .millimeters)),
            WeatherConditions(precipitation: Measurement(value: 500.25, unit: .millimeters))
        )
    ])
    func aValueNoWeatherCouldHaveDoesNotCount(sound: WeatherConditions, damaged: WeatherConditions) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func features(_ conditions: WeatherConditions) throws -> TrainingExample.WeatherConditionsFeatures? {
            let entries = [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight,
                source: .weather,
                conditions: conditions
            ))]
            let hours = midnight ..< midnight.addingTimeInterval(3_600)
            return try TrainingSet(entries: entries, migraineStarts: [], hours: hours).examples.first?.features.conditions
        }
        let missing = TrainingExample.WeatherConditionsFeatures()

        let actualSound = try features(sound)
        let actualDamaged = try features(damaged)

        #expect(actualSound != missing)
        #expect(actualDamaged == missing)
    }

    @Test func conditionsDatedOutsideTheRepresentableDatesDoNotCount() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight,
                source: .weather
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: .nan),
                source: .weather,
                conditions: WeatherConditions(cloudCover: 50)
            ))
        ]
        let hours = Date.distantPast ..< Date.distantFuture
        let expected = [TrainingExample.WeatherConditionsFeatures()]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.conditions)
        #expect(actual == expected)
    }

    // A second before Date.distantPast is finite, so only the dates' range keeps its humidity from
    // counting toward the 3-hour change of the hour three after it.
    @Test func conditionsASecondBeforeTheRepresentableDatesLeaveTheChangesMissing() throws {
        let earliest = Date.distantPast
        let entries = [(earliest.addingTimeInterval(-1), 20.0), (earliest.addingTimeInterval(3 * 3_600), 30)].map { date, percent in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: date,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: percent)
            ))
        }
        let hours = earliest ..< earliest.addingTimeInterval(4 * 3_600)
        let expected = [
            TrainingExample.ConditionFeatures(level: 30, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil)
        ]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.conditions.relativeHumidity)
        #expect(actual == expected)
    }
}
