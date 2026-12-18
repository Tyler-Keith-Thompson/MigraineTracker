import BarometerService
import Foundation
import PressureHistory
import Testing
@testable import TrainingSetModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole hour since 1970. Values are written in
// quarters, so every change between them is exact in a double.
@Suite
struct TrainingSetAirQualityTests {
    // A reading every hour from 0 to 24 but 1, the PM2.5 a quarter of the hour and the index twice
    // it. At 24 the change reaches back to 0; at 25 it would need hour 1; at 23 to before 0.
    @Test func aHistoryWithAirQualityGivesTheHandWorkedLevelsAndChanges() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ... 25).filter { $0 != 1 }.map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                airQuality: AirQuality(pm25: Double(hour) * 0.25, usAirQualityIndex: Double(hour) * 2)
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(26 * 3_600)
        let expected: [Int: TrainingExample.AirQualityFeatures] = [
            23: .init(pm25: .init(level: 5.75, twentyFourHourChange: nil), usAirQualityIndex: .init(level: 46, twentyFourHourChange: nil)),
            24: .init(pm25: .init(level: 6, twentyFourHourChange: 6), usAirQualityIndex: .init(level: 48, twentyFourHourChange: 48)),
            25: .init(pm25: .init(level: 6.25, twentyFourHourChange: nil), usAirQualityIndex: .init(level: 50, twentyFourHourChange: nil))
        ]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = Dictionary(uniqueKeysWithValues: sut.examples.map { (Int($0.hour.timeIntervalSince(midnight) / 3_600), $0.features.airQuality) })
        for hour in expected.keys.sorted() {
            #expect(actual[hour] == expected[hour], "hour \(hour)")
        }
    }

    // Each value at midnight is twice its value a day before and no two alike, so a value read into
    // another's place shows.
    @Test func everyAirQualityValueHasFeaturesOfItsOwn() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func air(_ scale: Double) -> AirQuality {
            AirQuality(
                pm25: 1 * scale, pm10: 2 * scale, ozone: 3 * scale, nitrogenDioxide: 4 * scale, usAirQualityIndex: 5 * scale,
                alderPollen: 6 * scale, birchPollen: 7 * scale, grassPollen: 8 * scale, mugwortPollen: 9 * scale,
                olivePollen: 10 * scale, ragweedPollen: 11 * scale
            )
        }
        let entries = [(-24.0, 1.0), (0, 2)].map { hour, scale in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hour * 3_600),
                source: .weather,
                airQuality: air(scale)
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        func value(_ base: Double) -> TrainingExample.AirQualityValueFeatures {
            TrainingExample.AirQualityValueFeatures(level: base * 2, twentyFourHourChange: base)
        }
        let expected = TrainingExample.AirQualityFeatures(
            pm25: value(1), pm10: value(2), ozone: value(3), nitrogenDioxide: value(4), usAirQualityIndex: value(5),
            alderPollen: value(6), birchPollen: value(7), grassPollen: value(8), mugwortPollen: value(9),
            olivePollen: value(10), ragweedPollen: value(11)
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.airQuality)
        #expect(actual == expected)
    }

    // Readings kept before the app asked about the air, and air the source answered with no value,
    // as it answers the pollen in the US: every value missing.
    @Test(arguments: [nil, AirQuality()])
    func aHistoryWithoutAirQualityValuesGivesEveryValueMissing(airQuality: AirQuality?) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather,
            conditions: WeatherConditions(relativeHumidity: 50),
            airQuality: airQuality
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = TrainingExample.AirQualityFeatures()

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.airQuality)
        #expect(actual == expected)
    }

    // The pollutants modelled and the pollen not, as in the US: the pollen missing, the rest there.
    @Test func pollenTheSourceDoesNotModelIsMissingBesideThePollutants() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather,
            airQuality: AirQuality(pm25: 15.25, pm10: 15.5, ozone: 47, nitrogenDioxide: 41.5, usAirQualityIndex: 64)
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = TrainingExample.AirQualityFeatures(
            pm25: .init(level: 15.25, twentyFourHourChange: nil),
            pm10: .init(level: 15.5, twentyFourHourChange: nil),
            ozone: .init(level: 47, twentyFourHourChange: nil),
            nitrogenDioxide: .init(level: 41.5, twentyFourHourChange: nil),
            usAirQualityIndex: .init(level: 64, twentyFourHourChange: nil)
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.airQuality)
        #expect(actual == expected)
    }

    @Test func anAirQualityValueCountsUpToHalfAnHourBeforeTheHourAndNeverAfter() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let pressure = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))
        func index(_ value: Double, secondsFromTheHour offset: Double) -> PressureHistoryEntry {
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(offset),
                source: .weather,
                airQuality: AirQuality(usAirQualityIndex: value)
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected: [Double?] = [30, nil, nil]

        let actual = try [
            [pressure, index(30, secondsFromTheHour: -1_800)],
            [pressure, index(31, secondsFromTheHour: -1_801)],
            [pressure, index(32, secondsFromTheHour: 1)]
        ].map { entries in
            try TrainingSet(entries: entries, migraineStarts: [], hours: hours).examples.first?.features.airQuality.usAirQualityIndex?.level
        }

        #expect(actual == expected)
    }

    // A reading kept before the app asked about the air can share its moment with one that has it:
    // the one with it gives the value, whichever comes first. Of two with a value, the lower counts.
    @Test func ofReadingsTakenAtOneMomentAnyWithTheValueGivesItAndTheLowestCounts() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func reading(ozone: Double?) -> PressureHistoryEntry {
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight,
                source: .weather,
                airQuality: ozone.map { AirQuality(ozone: $0) }
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected: [Double?] = [74, 74, 40.5, 40.5]

        let actual = try [
            [reading(ozone: nil), reading(ozone: 74)],
            [reading(ozone: 74), reading(ozone: nil)],
            [reading(ozone: 74), reading(ozone: 40.5)],
            [reading(ozone: 40.5), reading(ozone: 74)]
        ].map { entries in
            try TrainingSet(entries: entries, migraineStarts: [], hours: hours).examples.first?.features.airQuality.ozone?.level
        }

        #expect(actual == expected)
    }

    @Test func aBarometerReadingsAirQualityDoesNotCount() throws {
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
                airQuality: AirQuality(pm25: 12)
            ))
        ]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = TrainingExample.AirQualityFeatures()

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.airQuality)
        #expect(actual == expected)
    }

    // The day before has air quality but a damaged pressure: it gives no example of its own, and its
    // air still counts for the change after it.
    @Test func airQualityCountsWithoutItsReadingsPressure() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [(-24.0, Double.nan, 20.0), (0, 1_013, 12.5)].map { hour, pressure, value in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hour * 3_600),
                source: .weather,
                airQuality: AirQuality(nitrogenDioxide: value)
            ))
        }
        let hours = midnight.addingTimeInterval(-24 * 3_600) ..< midnight.addingTimeInterval(3_600)
        let expected = [TrainingExample.AirQualityValueFeatures(level: 12.5, twentyFourHourChange: -7.5)]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.airQuality.nitrogenDioxide)
        #expect(actual == expected)
    }

    // Each first value is the edge of what counts and each second just past it, or not a number.
    @Test(arguments: [
        (AirQuality(pm25: 0), AirQuality(pm25: -0.25)),
        (AirQuality(pm25: 5_000), AirQuality(pm25: 5_000.25)),
        (AirQuality(pm10: 5_000), AirQuality(pm10: .nan)),
        (AirQuality(ozone: 5_000), AirQuality(ozone: .infinity)),
        (AirQuality(nitrogenDioxide: 0), AirQuality(nitrogenDioxide: -.infinity)),
        (AirQuality(usAirQualityIndex: 0), AirQuality(usAirQualityIndex: -0.25)),
        (AirQuality(usAirQualityIndex: 1_000), AirQuality(usAirQualityIndex: 1_000.25)),
        (AirQuality(alderPollen: 100_000), AirQuality(alderPollen: 100_000.25)),
        (AirQuality(birchPollen: 0), AirQuality(birchPollen: -0.25)),
        (AirQuality(grassPollen: 100_000), AirQuality(grassPollen: .nan)),
        (AirQuality(mugwortPollen: 100_000), AirQuality(mugwortPollen: 100_000.25)),
        (AirQuality(olivePollen: 0), AirQuality(olivePollen: -0.25)),
        (AirQuality(ragweedPollen: 100_000), AirQuality(ragweedPollen: 100_000.25))
    ])
    func anAirQualityValueNoAirCouldHaveDoesNotCount(sound: AirQuality, damaged: AirQuality) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func features(_ airQuality: AirQuality) throws -> TrainingExample.AirQualityFeatures? {
            let entries = [PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight,
                source: .weather,
                airQuality: airQuality
            ))]
            let hours = midnight ..< midnight.addingTimeInterval(3_600)
            return try TrainingSet(entries: entries, migraineStarts: [], hours: hours).examples.first?.features.airQuality
        }
        let missing = TrainingExample.AirQualityFeatures()

        let actualSound = try features(sound)
        let actualDamaged = try features(damaged)

        #expect(actualSound != missing)
        #expect(actualDamaged == missing)
    }

    @Test func airQualityDatedOutsideTheRepresentableDatesDoesNotCount() throws {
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
                airQuality: AirQuality(pm25: 12)
            ))
        ]
        let hours = Date.distantPast ..< Date.distantFuture
        let expected = [TrainingExample.AirQualityFeatures()]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.airQuality)
        #expect(actual == expected)
    }

    // A second before Date.distantPast is finite, so only the dates' range keeps its index from
    // counting toward the 24-hour change of the day after it.
    @Test func airQualityASecondBeforeTheRepresentableDatesLeavesTheChangeMissing() throws {
        let earliest = Date.distantPast
        let entries = [(earliest.addingTimeInterval(-1), 20.0), (earliest.addingTimeInterval(24 * 3_600), 30)].map { date, index in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: date,
                source: .weather,
                airQuality: AirQuality(usAirQualityIndex: index)
            ))
        }
        let hours = earliest ..< earliest.addingTimeInterval(25 * 3_600)
        let expected = [TrainingExample.AirQualityValueFeatures(level: 30, twentyFourHourChange: nil)]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.airQuality.usAirQualityIndex)
        #expect(actual == expected)
    }
}
