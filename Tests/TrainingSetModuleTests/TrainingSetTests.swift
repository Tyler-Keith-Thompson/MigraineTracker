import BarometerService
import Foundation
import PressureHistory
import Testing
@testable import TrainingSetModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole hour since 1970. Pressures are written in
// quarters of a hectopascal, so every change between them is exact in a double.
@Suite
struct TrainingSetTests {
    @Test func aSmallHistoryGivesTheHandWorkedFeaturesAndLabels() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = [(0, 1_020.0), (12, 1_016.0), (18, 1_014.5), (21, 1_013.0), (23, 1_012.5), (24, 1_011.0)].map { hour, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let barometer = [
            // Two minutes before 24:00.
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(24 * 3_600 - 120),
                source: .barometer
            )),
            // Five minutes before 23:00, the most a barometer reading may be.
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_001.25, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(23 * 3_600 - 300),
                source: .barometer
            )),
            // Six minutes before 21:00: too old to count.
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_002.0, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(21 * 3_600 - 360),
                source: .barometer
            )),
            // The hour from 17:00 summed up, which counts at 18:00.
            PressureHistoryEntry.hourly(HourlyPressure(
                start: midnight.addingTimeInterval(17 * 3_600),
                mean: Measurement(value: 1_003.0, unit: .hectopascals),
                minimum: Measurement(value: 1_002.5, unit: .hectopascals),
                maximum: Measurement(value: 1_003.5, unit: .hectopascals),
                count: 42,
                source: .barometer,
                location: nil
            ))
        ]
        let migraineStarts = [midnight.addingTimeInterval(23 * 3_600 + 1_800), midnight.addingTimeInterval(100 * 3_600)]
        let hours = midnight ..< midnight.addingTimeInterval(25 * 3_600)
        func hour(_ hour: Double) -> Date {
            midnight.addingTimeInterval(hour * 3_600)
        }
        // In GMT, the calendar a training set counts in unless given another: midnight starts a
        // Wednesday, the fourth day of a week from Sunday.
        func time(hourOfDay: Double, weekday: Double) -> TrainingExample.TimeFeatures {
            TrainingExample.TimeFeatures(
                hourSine: sin(2 * Double.pi * hourOfDay / 24),
                hourCosine: cos(2 * Double.pi * hourOfDay / 24),
                weekdaySine: sin(2 * Double.pi * weekday / 7),
                weekdayCosine: cos(2 * Double.pi * weekday / 7),
                isWeekend: false,
                isHoliday: nil
            )
        }
        let expected = [
            TrainingExample(hour: hour(0), features: .init(
                weather: .init(
                    level: 1_020,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil,
                forecast: .init(pressure: .init(sixHourChange: nil, twelveHourChange: -4, twentyFourHourChange: -9)),
                time: time(hourOfDay: 0, weekday: 3)
            ), label: true),
            TrainingExample(hour: hour(12), features: .init(
                weather: .init(
                    level: 1_016,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: -4,
                    twentyFourHourChange: nil
                ),
                barometer: nil,
                forecast: .init(pressure: .init(sixHourChange: -1.5, twelveHourChange: -5, twentyFourHourChange: nil)),
                time: time(hourOfDay: 12, weekday: 3)
            ), label: true),
            TrainingExample(hour: hour(18), features: .init(
                weather: .init(
                    level: 1_014.5,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: -1.5,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: .init(
                    level: 1_003,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                forecast: .init(pressure: .init(sixHourChange: -3.5, twelveHourChange: nil, twentyFourHourChange: nil)),
                time: time(hourOfDay: 18, weekday: 3)
            ), label: true),
            TrainingExample(hour: hour(21), features: .init(
                weather: .init(
                    level: 1_013,
                    rateOfChange: nil,
                    threeHourChange: -1.5,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: nil,
                forecast: .init(pressure: .init(sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil)),
                time: time(hourOfDay: 21, weekday: 3)
            ), label: true),
            TrainingExample(hour: hour(23), features: .init(
                weather: .init(
                    level: 1_012.5,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                barometer: .init(
                    level: 1_001.25,
                    rateOfChange: nil,
                    threeHourChange: nil,
                    sixHourChange: nil,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                forecast: .init(pressure: .init(sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil)),
                time: time(hourOfDay: 23, weekday: 3)
            ), label: true),
            TrainingExample(hour: hour(24), features: .init(
                weather: .init(
                    level: 1_011,
                    rateOfChange: -1.5,
                    threeHourChange: -2,
                    sixHourChange: -3.5,
                    twelveHourChange: -5,
                    twentyFourHourChange: -9
                ),
                barometer: .init(
                    level: 1_000,
                    rateOfChange: -1.25,
                    threeHourChange: nil,
                    sixHourChange: -3,
                    twelveHourChange: nil,
                    twentyFourHourChange: nil
                ),
                forecast: .init(pressure: .init(sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil)),
                time: time(hourOfDay: 0, weekday: 4)
            ), label: false)
        ]
        let expectedHorizon = 24

        let sut = try TrainingSet(entries: weather + barometer, migraineStarts: migraineStarts, hours: hours)

        #expect(sut.examples == expected)
        #expect(sut.horizonInHours == expectedHorizon)
    }

    @Test func aShorterHorizonLabelsOnlyTheHoursThatCloseToAStart() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0, 12, 18, 21, 23, 24].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let migraineStarts = [midnight.addingTimeInterval(23 * 3_600 + 1_800)]
        let hours = midnight ..< midnight.addingTimeInterval(25 * 3_600)
        let expected = [false, false, false, true, true, false]

        let sut = try TrainingSet(entries: entries, migraineStarts: migraineStarts, hours: hours, horizonInHours: 3)

        let actual = sut.examples.map(\.label)
        #expect(actual == expected)
    }

    @Test func hoursWithoutAWeatherReadingAreSkipped() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = [0, 1, 5].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        // The barometer has the hours the weather lacks, which alone make no example.
        let barometer = [2, 3, 4].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 990, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .barometer
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(10 * 3_600)
        let expected = [0.0, 1, 5].map { midnight.addingTimeInterval($0 * 3_600) }

        let sut = try TrainingSet(entries: weather + barometer, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.hour)
        #expect(actual == expected)
    }

    @Test func noEntriesGiveNoExamples() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hours = midnight ..< midnight.addingTimeInterval(48 * 3_600)
        let migraineStarts = [midnight.addingTimeInterval(3_600)]

        let sut = try TrainingSet(entries: [PressureHistoryEntry](), migraineStarts: migraineStarts, hours: hours)

        #expect(sut.examples.isEmpty)
    }

    @Test func onlyBarometerReadingsGiveNoExamples() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 990, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .barometer
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(5 * 3_600)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        #expect(sut.examples.isEmpty)
    }

    @Test func oneReadingGivesOneExampleWithNoChanges() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013.25, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = [TrainingExample(hour: midnight, features: .init(
            weather: .init(
                level: 1_013.25,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            forecast: .init(pressure: .init(sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil)),
            // Midnight of a Wednesday in GMT.
            time: TrainingExample.TimeFeatures(
                hourSine: 0,
                hourCosine: 1,
                weekdaySine: sin(2 * Double.pi * 3 / 7),
                weekdayCosine: cos(2 * Double.pi * 3 / 7),
                isWeekend: false,
                isHoliday: nil
            )
        ), label: false)]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        #expect(sut.examples == expected)
    }

    @Test func theRangeHoldsItsLowerBoundsHourButNotItsUpperBounds() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ... 4).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let hours = midnight.addingTimeInterval(3_600) ..< midnight.addingTimeInterval(3 * 3_600)
        let expected = [1.0, 2].map { midnight.addingTimeInterval($0 * 3_600) }

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.hour)
        #expect(actual == expected)
    }

    @Test func aRangeStartingMidHourBeginsAtTheNextWholeHour() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ... 2).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let hours = midnight.addingTimeInterval(1) ..< midnight.addingTimeInterval(2 * 3_600 + 1)
        let expected = [1.0, 2].map { midnight.addingTimeInterval($0 * 3_600) }

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.hour)
        #expect(actual == expected)
    }

    @Test func anEmptyRangeGivesNoExamples() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_010, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: midnight ..< midnight)

        #expect(sut.examples.isEmpty)
    }

    @Test func anEndlessRangeHoldsEveryHourWithAReading() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0, 100_000].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let hours = Date(timeIntervalSince1970: -.infinity) ..< Date(timeIntervalSince1970: .infinity)
        let expected = [0.0, 100_000].map { midnight.addingTimeInterval($0 * 3_600) }

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.hour)
        #expect(actual == expected)
    }

    @Test func aWeatherReadingCountsUpToHalfAnHourBeforeTheHour() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        // Hour 1's reading is half an hour before it; hour 3's a second more; hour 5's a second
        // after hour 4, too late for it and too early for hour 5.
        let offsets: [TimeInterval] = [1_800, 8_999, 14_401]
        let entries = offsets.map { offset in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(offset),
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(10 * 3_600)
        let expected = [midnight.addingTimeInterval(3_600)]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.hour)
        #expect(actual == expected)
    }

    @Test func aBarometerReadingCountsUpToFiveMinutesBeforeTheHour() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = (0 ..< 3).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        // Hour 0's is five minutes before it, hour 1's a second more, and hour 2's a second after it.
        let offsets: [TimeInterval] = [-300, 3_299, 7_201]
        let barometer = offsets.map { offset in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 990, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(offset),
                source: .barometer
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3 * 3_600)
        let expected: [Double?] = [990, nil, nil]

        let sut = try TrainingSet(entries: weather + barometer, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.barometer?.level)
        #expect(actual == expected)
    }

    @Test func theLatestReadingBeforeTheHourCounts() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [(-1_200.0, 1_000.0), (-60, 1_005), (-600, 1_010)].map { offset, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(offset),
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected: [Double] = [1_005]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.weather.level)
        #expect(actual == expected)
    }

    @Test func ofReadingsTakenAtOneMomentTheLowestPressureCounts() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [1_012.0, 1_009, 1_011].map { pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight,
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected: [Double] = [1_009]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.weather.level)
        #expect(actual == expected)
    }

    @Test func pressuresAreInHectopascalsWhateverTheirUnit() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = Measurement(value: 101.325, unit: UnitPressure.kilopascals).converted(to: .hectopascals).value

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.weather.level)
        #expect(actual == expected)
    }

    @Test func eachChangeLooksBackItsOwnNumberOfHours() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let pressures: [(hour: Double, pressure: Double)] = [(-24, 1_000), (-12, 1_001), (-6, 1_002.5), (-3, 1_004), (-1, 1_007), (0, 1_010)]
        let entries = pressures.map { hour, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hour * 3_600),
                source: .barometer
            ))
        } + [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_020, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = TrainingExample.SeriesFeatures(
            level: 1_010,
            rateOfChange: 3,
            threeHourChange: 6,
            sixHourChange: 7.5,
            twelveHourChange: 9,
            twentyFourHourChange: 10
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.barometer)
        #expect(actual == expected)
    }

    @Test func aChangeLooksBackOnlyToTheWholeHourItNames() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        // Readings at 2 and 4 hours before, either side of the 3-hour mark, and 23 hours before.
        let entries = [(-4.0, 1_000.0), (-2, 1_001), (-23, 1_002), (0, 1_010)].map { hour, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(hour * 3_600),
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = TrainingExample.SeriesFeatures(
            level: 1_010,
            rateOfChange: nil,
            threeHourChange: nil,
            sixHourChange: nil,
            twelveHourChange: nil,
            twentyFourHourChange: nil
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = try #require(sut.examples.first?.features.weather)
        #expect(actual == expected)
    }

    @Test func anHourSummedUpCountsAtTheEndOfItsHour() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.hourly(HourlyPressure(
                start: midnight,
                mean: Measurement(value: 1_008, unit: .hectopascals),
                minimum: Measurement(value: 1_007, unit: .hectopascals),
                maximum: Measurement(value: 1_009, unit: .hectopascals),
                count: 60,
                source: .weather,
                location: nil
            ))
        ]
        let hours = midnight ..< midnight.addingTimeInterval(5 * 3_600)
        let expectedHours = [midnight.addingTimeInterval(3_600)]
        let expectedLevels: [Double] = [1_008]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        #expect(sut.examples.map(\.hour) == expectedHours)
        #expect(sut.examples.map(\.features.weather.level) == expectedLevels)
    }

    @Test func anHourSummingUpNoReadingDoesNotCount() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0, -1].map { count in
            PressureHistoryEntry.hourly(HourlyPressure(
                start: midnight,
                mean: Measurement(value: 1_008, unit: .hectopascals),
                minimum: Measurement(value: 1_007, unit: .hectopascals),
                maximum: Measurement(value: 1_009, unit: .hectopascals),
                count: count,
                source: .weather,
                location: nil
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(5 * 3_600)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        #expect(sut.examples.isEmpty)
    }

    @Test func damagedPressuresDoNotCount() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let damaged = [Double.nan, .infinity, -.infinity, 0, -1, 2_000].enumerated().map { hour, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let sound = [0.01, 1_999.99].enumerated().map { hour, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(10 + hour) * 3_600),
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(20 * 3_600)
        let expected = [10.0, 11].map { midnight.addingTimeInterval($0 * 3_600) }

        let sut = try TrainingSet(entries: damaged + sound, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.hour)
        #expect(actual == expected)
    }

    @Test func aDamagedReadingAtTheSameMomentDoesNotHideASoundOne() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [-5.0, 1_010].map { pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight,
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected: [Double] = [1_010]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.weather.level)
        #expect(actual == expected)
    }

    @Test func readingsDatedOutsideTheRepresentableDatesDoNotCount() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let dates = [
            Date(timeIntervalSince1970: .nan),
            Date(timeIntervalSince1970: .infinity),
            Date(timeIntervalSince1970: 1e300),
            Date.distantFuture.addingTimeInterval(1),
            midnight
        ]
        let entries = dates.map { date in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: date,
                source: .weather
            ))
        }
        let hours = Date(timeIntervalSince1970: -.infinity) ..< Date(timeIntervalSince1970: .infinity)
        let expected = [midnight]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.hour)
        #expect(actual == expected)
    }

    // A second before Date.distantPast is finite and within half an hour of a whole hour, so only the
    // dates' range keeps it from counting toward the 3-hour change of the hour three after it.
    @Test func aReadingASecondBeforeTheRepresentableDatesLeavesTheChangesMissing() throws {
        let earliest = Date.distantPast
        let entries = [(earliest.addingTimeInterval(-1), 1_000.0), (earliest.addingTimeInterval(3 * 3_600), 1_006)].map { date, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: date,
                source: .weather
            ))
        }
        let hours = earliest ..< earliest.addingTimeInterval(4 * 3_600)
        let expected: [Double?] = [nil]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.weather.threeHourChange)
        #expect(actual == expected)
    }

    @Test func aMigraineStartingAtTheHourDoesNotLabelIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_010, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = [false]

        let sut = try TrainingSet(entries: entries, migraineStarts: [midnight], hours: hours)

        let actual = sut.examples.map(\.label)
        #expect(actual == expected)
    }

    @Test func aMigraineStartingASecondAfterTheHourLabelsIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_010, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = [true]

        let sut = try TrainingSet(entries: entries, migraineStarts: [midnight.addingTimeInterval(1)], hours: hours)

        let actual = sut.examples.map(\.label)
        #expect(actual == expected)
    }

    @Test func aMigraineStartingAtTheHorizonLabelsTheHour() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_010, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = [true]

        let sut = try TrainingSet(entries: entries, migraineStarts: [midnight.addingTimeInterval(24 * 3_600)], hours: hours)

        let actual = sut.examples.map(\.label)
        #expect(actual == expected)
    }

    @Test func aMigraineStartingASecondPastTheHorizonDoesNotLabelTheHour() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_010, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = [false]

        let sut = try TrainingSet(entries: entries, migraineStarts: [midnight.addingTimeInterval(24 * 3_600 + 1)], hours: hours)

        let actual = sut.examples.map(\.label)
        #expect(actual == expected)
    }

    @Test func aOneHourHorizonLabelsOnlyTheHourBeforeAStart() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 4).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(4 * 3_600)
        let migraineStarts = [midnight.addingTimeInterval(2 * 3_600 + 60)]
        let expected = [false, false, true, false]

        let sut = try TrainingSet(entries: entries, migraineStarts: migraineStarts, hours: hours, horizonInHours: 1)

        let actual = sut.examples.map(\.label)
        #expect(actual == expected)
    }

    @Test func everyHourKeepsItsExampleThoseJustAfterAMigraineIncluded() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 6).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(6 * 3_600)
        let migraineStarts = [midnight.addingTimeInterval(1_800), midnight.addingTimeInterval(4 * 3_600 + 1_800)]
        let expected = [true, false, false, true, true, false]

        let sut = try TrainingSet(entries: entries, migraineStarts: migraineStarts, hours: hours, horizonInHours: 2)

        let actual = sut.examples.map(\.label)
        #expect(actual == expected)
    }

    @Test func damagedMigraineStartsDoNotLabel() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_010, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let migraineStarts = [Date(timeIntervalSince1970: .nan), Date(timeIntervalSince1970: .infinity)]
        let expected = [false]

        let sut = try TrainingSet(entries: entries, migraineStarts: migraineStarts, hours: hours, horizonInHours: Int.max)

        let actual = sut.examples.map(\.label)
        #expect(actual == expected)
    }

    @Test func damagedMigraineStartsDoNotHideSoundOnes() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 6).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(6 * 3_600)
        let migraineStarts = [
            Date(timeIntervalSince1970: .nan),
            midnight.addingTimeInterval(4 * 3_600 + 1_800),
            Date(timeIntervalSince1970: .nan),
            midnight.addingTimeInterval(1_800),
            Date(timeIntervalSince1970: .nan),
            midnight.addingTimeInterval(2 * 3_600 + 1_800)
        ]
        let expected = [true, false, true, false, true, false]

        let sut = try TrainingSet(entries: entries, migraineStarts: migraineStarts, hours: hours, horizonInHours: 1)

        let actual = sut.examples.map(\.label)
        #expect(actual == expected)
    }

    @Test func aHorizonOfNoHoursThrowsNonPositiveHorizon() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hours = midnight ..< midnight.addingTimeInterval(3_600)

        #expect(throws: TrainingSet.NonPositiveHorizon()) {
            try TrainingSet(entries: [PressureHistoryEntry](), migraineStarts: [], hours: hours, horizonInHours: 0)
        }
    }

    @Test func aNegativeHorizonThrowsNonPositiveHorizon() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hours = midnight ..< midnight.addingTimeInterval(3_600)

        #expect(throws: TrainingSet.NonPositiveHorizon()) {
            try TrainingSet(entries: [PressureHistoryEntry](), migraineStarts: [], hours: hours, horizonInHours: -1)
        }
    }

    @Test func theHorizonIsADayUnlessGiven() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = 24

        let sut = try TrainingSet(entries: [PressureHistoryEntry](), migraineStarts: [], hours: hours)

        #expect(sut.horizonInHours == expected)
        #expect(TrainingSet.defaultHorizonInHours == expected)
    }
}
