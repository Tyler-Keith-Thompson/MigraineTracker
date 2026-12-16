import Afluent
import BarometerService
import DependencyInjection
import Foundation
import PressureHistory
import Testing

// Compaction on the default store, kept in memory. Every test compacts at the same `now`,
// 2026-12-15 15:12 UTC (1_797_349_920). 90 days before it is 1_789_573_920, in the hour starting at
// 1_789_570_800 (hour 497_103 since 1970): the hours before that one are summed up, it and those
// after are kept as taken.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryCompactionTests {
    @Test func laterReadingsInASourcesMinuteAreRemovedAndTheEarliestKept() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let earliest = PressureReading(
                pressure: Measurement(value: 101.2, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_340_000),
                source: .barometer
            )
            let later = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_340_010),
                source: .barometer
            )
            let last = PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_340_019),
                source: .barometer
            )
            let nextMinute = PressureReading(
                pressure: Measurement(value: 100.8, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_340_020),
                source: .barometer
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [earliest, nextMinute]
            let expectedChange = PressureHistoryCompaction(thinnedReadings: 2, summarizedReadings: 0, summarizedHours: 0)

            let sut = Container.pressureHistoryStore()
            try await sut.append([later, last, nextMinute, earliest]).execute()
            let actualChange = try await sut.compact(now: now).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actualChange == expectedChange)
            #expect(actual == expected)
        }
    }

    @Test func readingsAtTheSameMomentKeepTheLowerPressure() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let moment = Date(timeIntervalSince1970: 1_797_340_000)
            let higher = PressureReading(pressure: Measurement(value: 101.2, unit: .kilopascals), timestamp: moment, source: .barometer)
            let lower = PressureReading(pressure: Measurement(value: 101.1, unit: .kilopascals), timestamp: moment, source: .barometer)
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [lower]

            let sut = Container.pressureHistoryStore()
            try await sut.append([higher, lower]).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func eachSourceKeepsItsOwnReadingOfAMinute() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let barometer = PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_339_600),
                source: .barometer
            )
            let weather = PressureReading(
                pressure: Measurement(value: 101.3, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_339_600),
                source: .weather
            )
            let duplicateWeather = PressureReading(
                pressure: Measurement(value: 101.3, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_339_600),
                source: .weather
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedSources: Set<PressureSource> = [.barometer, .weather]
            let expectedCount = 2

            let sut = Container.pressureHistoryStore()
            try await sut.append([barometer, weather, duplicateWeather]).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual.count == expectedCount)
            #expect(Set(actual.map(\.source)) == expectedSources)
        }
    }

    @Test func anOldHoursBarometerReadingsBecomeItsMeanLowestHighestAndCount() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let hourStart = Date(timeIntervalSince1970: 1_789_567_200)
            let readings = [100.0, 101.0, 102.5].enumerated().map { minute, kilopascals in
                PressureReading(
                    pressure: Measurement(value: kilopascals, unit: .kilopascals),
                    timestamp: hourStart.addingTimeInterval(Double(minute) * 600 + 15),
                    source: .barometer
                )
            }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [
                PressureHistoryEntry.hourly(HourlyPressure(
                    start: hourStart,
                    mean: Measurement(value: 101.16666666666667, unit: .kilopascals),
                    minimum: Measurement(value: 100.0, unit: .kilopascals),
                    maximum: Measurement(value: 102.5, unit: .kilopascals),
                    count: 3,
                    source: .barometer,
                    location: nil
                ))
            ]
            let expectedChange = PressureHistoryCompaction(thinnedReadings: 0, summarizedReadings: 3, summarizedHours: 1)

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actualChange = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actualChange == expectedChange)
            #expect(actual == expected)
        }
    }

    @Test func anHourWithOneReadingIsSummedUpAsThatReading() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let reading = PressureReading(
                pressure: Measurement(value: 101.325, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_789_567_200 + 1_234),
                source: .barometer,
                location: Coordinate(latitude: 47.6, longitude: -122.3)
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [
                PressureHistoryEntry.hourly(HourlyPressure(
                    start: Date(timeIntervalSince1970: 1_789_567_200),
                    mean: Measurement(value: 101.325, unit: .kilopascals),
                    minimum: Measurement(value: 101.325, unit: .kilopascals),
                    maximum: Measurement(value: 101.325, unit: .kilopascals),
                    count: 1,
                    source: .barometer,
                    location: Coordinate(latitude: 47.6, longitude: -122.3)
                ))
            ]

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEmptyHourGetsNoSummary() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            // Readings two hours apart; the hour between holds none.
            let readings = [1_789_560_000.0, 1_789_567_200].map { seconds in
                PressureReading(
                    pressure: Measurement(value: 101, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: seconds),
                    source: .barometer
                )
            }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [Date(timeIntervalSince1970: 1_789_560_000), Date(timeIntervalSince1970: 1_789_567_200)]

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: interval).execute().map(\.timestamp)

            #expect(actual == expected)
        }
    }

    @Test func anOldHoursReadingsAreThinnedToOneAMinuteBeforeTheyAreSummedUp() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let first = PressureReading(
                pressure: Measurement(value: 100, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_789_567_200),
                source: .barometer
            )
            let sameMinute = PressureReading(
                pressure: Measurement(value: 110, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_789_567_230),
                source: .barometer
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedPressures = [100.0, 100.0, 100.0]
            let expectedCount = 1
            let expectedChange = PressureHistoryCompaction(thinnedReadings: 1, summarizedReadings: 1, summarizedHours: 1)

            let sut = Container.pressureHistoryStore()
            try await sut.append([first, sameMinute]).execute()
            let actualChange = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actualChange == expectedChange)
            guard case .hourly(let hourly) = try #require(actual.first) else {
                Issue.record("Expected an hourly summary")
                return
            }
            let actualPressures = [hourly.mean, hourly.minimum, hourly.maximum].map { $0.converted(to: .kilopascals).value }
            #expect(actualPressures == expectedPressures)
            #expect(hourly.count == expectedCount)
        }
    }

    // The boundary: the last second of the hour before the one 90 days back is summed up; the
    // first second of that hour, before the 90 days are up, the moment they are, and after it stay
    // as taken.
    @Test func onlyHoursThatEndedNinetyDaysOrMoreBeforeNowAreSummedUp() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let timestamps = [1_789_570_799.0, 1_789_570_800, 1_789_573_919, 1_789_573_920, 1_789_573_980]
            let readings = timestamps.map { seconds in
                PressureReading(
                    pressure: Measurement(value: 101, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: seconds),
                    source: .barometer
                )
            }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [String] = ["hourly 1789567200", "reading 1789570800", "reading 1789573919", "reading 1789573920", "reading 1789573980"]

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: interval).execute().map { entry in
                switch entry {
                case .reading(let reading): "reading \(Int(reading.timestamp.timeIntervalSince1970))"
                case .hourly(let hourly): "hourly \(Int(hourly.start.timeIntervalSince1970))"
                }
            }

            #expect(actual == expected)
        }
    }

    @Test func oldWeatherReadingsStayAsTakenBesideTheBarometersSummary() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let weather = PressureReading(
                pressure: Measurement(value: 101.5, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_789_567_200),
                source: .weather
            )
            let barometer = PressureReading(
                pressure: Measurement(value: 99.5, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_789_567_500),
                source: .barometer
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [
                PressureHistoryEntry.reading(weather),
                .hourly(HourlyPressure(
                    start: Date(timeIntervalSince1970: 1_789_567_200),
                    mean: Measurement(value: 99.5, unit: .kilopascals),
                    minimum: Measurement(value: 99.5, unit: .kilopascals),
                    maximum: Measurement(value: 99.5, unit: .kilopascals),
                    count: 1,
                    source: .barometer,
                    location: nil
                ))
            ]

            let sut = Container.pressureHistoryStore()
            try await sut.append([weather, barometer]).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: interval).execute()

            // Both at the hour's start, in no set order.
            #expect(actual.count == expected.count)
            #expect(Set(actual) == Set(expected))
        }
    }

    @Test func aSecondRunChangesNothing() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 100, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_200),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_210),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 102, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_900),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101.4, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_200),
                    source: .weather
                ),
                PressureReading(
                    pressure: Measurement(value: 101, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_340_000),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101.1, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_340_001),
                    source: .barometer
                )
            ]
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedChange = PressureHistoryCompaction.unchanged

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            _ = try await sut.compact(now: now).execute()
            let expected = try await sut.entries(in: interval).execute()
            let actualChange = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actualChange == expectedChange)
            #expect(actual == expected)
        }
    }

    // The earlier summary's lowest and highest lie outside the late reading, and its location
    // stands, though the late reading has one too.
    @Test func anHourThatGainsReadingsAfterItWasSummedUpIsMergedWeightedByCount() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let hourStart = 1_789_567_200.0
            let first = [100.0, 102.0, 104.0].enumerated().map { minute, kilopascals in
                PressureReading(
                    pressure: Measurement(value: kilopascals, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: hourStart + Double(minute) * 60),
                    source: .barometer,
                    location: Coordinate(latitude: 1, longitude: 2)
                )
            }
            let late = PressureReading(
                pressure: Measurement(value: 102, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: hourStart + 1_800),
                source: .barometer,
                location: Coordinate(latitude: 3, longitude: 4)
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [
                PressureHistoryEntry.hourly(HourlyPressure(
                    start: Date(timeIntervalSince1970: hourStart),
                    mean: Measurement(value: 102, unit: .kilopascals),
                    minimum: Measurement(value: 100, unit: .kilopascals),
                    maximum: Measurement(value: 104, unit: .kilopascals),
                    count: 4,
                    source: .barometer,
                    location: Coordinate(latitude: 1, longitude: 2)
                ))
            ]
            let expectedChange = PressureHistoryCompaction(thinnedReadings: 0, summarizedReadings: 1, summarizedHours: 1)

            let sut = Container.pressureHistoryStore()
            try await sut.append(first).execute()
            _ = try await sut.compact(now: now).execute()
            try await sut.append([late]).execute()
            let actualChange = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actualChange == expectedChange)
            #expect(actual == expected)
        }
    }

    @Test func aSummarysLocationIsItsEarliestReadingsThatHadOne() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 100, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_200),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 100, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_800),
                    source: .barometer,
                    location: Coordinate(latitude: 1, longitude: 2)
                ),
                PressureReading(
                    pressure: Measurement(value: 100, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_500),
                    source: .barometer,
                    location: Coordinate(latitude: 3, longitude: 4)
                )
            ]
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: Coordinate? = Coordinate(latitude: 3, longitude: 4)

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.readings(in: interval).execute().first?.location

            #expect(actual == expected)
        }
    }

    @Test func readingsAndSummariesComeBackTogetherInTimeOrder() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 101, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_340_000),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_300),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_570_000),
                    source: .weather
                ),
                PressureReading(
                    pressure: Measurement(value: 101, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_780_000_100),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_000_000),
                    source: .weather
                )
            ]
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = ["hourly 1779998400", "reading 1789000000", "hourly 1789567200", "reading 1789570000", "reading 1797340000"]

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: interval).execute().map { entry in
                switch entry {
                case .reading(let reading): "reading \(Int(reading.timestamp.timeIntervalSince1970))"
                case .hourly(let hourly): "hourly \(Int(hourly.start.timeIntervalSince1970))"
                }
            }

            #expect(actual == expected)
        }
    }

    // A summary is in a range when its hour starts in it, and readings(in:) gives it as one
    // reading at its mean, taken at the hour's start.
    @Test func aRangeHoldsTheSummariesOfHoursStartingInItAsMeanReadings() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 100, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_563_600 + 3_000),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 102, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_200 + 100),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 104, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_200 + 200),
                    source: .barometer
                )
            ]
            // From inside the first hour to the second's start: the first's summary starts before it.
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_789_563_600 + 1), end: Date(timeIntervalSince1970: 1_789_567_200))
            let expected = [
                PressureReading(
                    pressure: Measurement(value: 103, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_789_567_200),
                    source: .barometer
                )
            ]

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEmptyHistoryCompactsToNothing() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let expected = PressureHistoryCompaction.unchanged

            let sut = Container.pressureHistoryStore()
            let actual = try await sut.compact(now: now).execute()

            #expect(actual == expected)
        }
    }

    // The pass runs on through years with nothing kept in them to the next day that holds
    // something, and reads past the first day of hours.
    @Test func readingsMoreThanADayApartAreAllCompacted() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let days = [0.0, 1, 2, 400, 2_000].map { $0 * 86_400 + 1_600_000_000 }
            let readings = days.flatMap { seconds in
                [0.0, 5].map { offset in
                    PressureReading(
                        pressure: Measurement(value: 101, unit: .kilopascals),
                        timestamp: Date(timeIntervalSince1970: seconds + offset),
                        source: .barometer
                    )
                }
            }
            let expected = PressureHistoryCompaction(thinnedReadings: 5, summarizedReadings: 5, summarizedHours: 5)

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actual = try await sut.compact(now: now).execute()

            #expect(actual == expected)
        }
    }

    // Of the same moment and pressure, the one with a location is kept, then the lower latitude,
    // then the lower longitude, whichever order the readings were kept in.
    @Test(arguments: [false, true])
    func readingsAtTheSameMomentAndPressureKeepALocationThenTheLowerLatitudeThenLongitude(reversed: Bool) async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let pressure = Measurement(value: 101.2, unit: UnitPressure.kilopascals)
            let first = Date(timeIntervalSince1970: 1_797_340_000)
            let second = Date(timeIntervalSince1970: 1_797_340_060)
            let third = Date(timeIntervalSince1970: 1_797_340_120)
            let unlocated = PressureReading(pressure: pressure, timestamp: first, source: .barometer)
            let located = PressureReading(
                pressure: pressure,
                timestamp: first,
                source: .barometer,
                location: Coordinate(latitude: 9, longitude: 9)
            )
            let higherLatitude = PressureReading(
                pressure: pressure,
                timestamp: second,
                source: .barometer,
                location: Coordinate(latitude: 3, longitude: 1)
            )
            let lowerLatitude = PressureReading(
                pressure: pressure,
                timestamp: second,
                source: .barometer,
                location: Coordinate(latitude: 2, longitude: 8)
            )
            let higherLongitude = PressureReading(
                pressure: pressure,
                timestamp: third,
                source: .barometer,
                location: Coordinate(latitude: 4, longitude: 6)
            )
            let lowerLongitude = PressureReading(
                pressure: pressure,
                timestamp: third,
                source: .barometer,
                location: Coordinate(latitude: 4, longitude: 5)
            )
            let kept = [unlocated, located, higherLatitude, lowerLatitude, higherLongitude, lowerLongitude]
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [located, lowerLatitude, lowerLongitude]

            let sut = Container.pressureHistoryStore()
            try await sut.append(reversed ? kept.reversed() : kept).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // A pressure that isn't a number, or is infinite, takes no minute from a finite reading, stays
    // out of the hour's summary, and is left as it was kept; a second run changes nothing.
    @Test func pressuresThatAreNotFiniteStayOutOfAnOldHoursSummaryAndAreLeftAsTheyAre() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let hourStart = 1_789_567_200.0
            let pressures: [(seconds: Double, kilopascals: Double)] = [
                (0, .nan), (10, 100), (60, .infinity), (120, 102), (180, -.infinity)
            ]
            let readings = pressures.map { reading in
                PressureReading(
                    pressure: Measurement(value: reading.kilopascals, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: hourStart + reading.seconds),
                    source: .barometer
                )
            }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedSummaries = [
                HourlyPressure(
                    start: Date(timeIntervalSince1970: hourStart),
                    mean: Measurement(value: 101, unit: .kilopascals),
                    minimum: Measurement(value: 100, unit: .kilopascals),
                    maximum: Measurement(value: 102, unit: .kilopascals),
                    count: 2,
                    source: .barometer,
                    location: nil
                )
            ]
            // NaN never equals itself, so the readings left are pinned by their times and bits.
            let expectedLeft = ["1789567200 nan", "1789567260 inf", "1789567380 -inf"]
            let expectedChange = PressureHistoryCompaction(thinnedReadings: 0, summarizedReadings: 2, summarizedHours: 1)
            let expectedSecondChange = PressureHistoryCompaction.unchanged

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actualChange = try await sut.compact(now: now).execute()
            let actualSecondChange = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: interval).execute()

            let actualSummaries = actual.compactMap { entry -> HourlyPressure? in
                if case .hourly(let hourly) = entry { hourly } else { nil }
            }
            let actualLeft = actual.compactMap { entry -> String? in
                if case .reading(let reading) = entry { "\(Int(reading.timestamp.timeIntervalSince1970)) \(reading.pressure.value)" } else { nil }
            }
            .sorted()
            #expect(actualChange == expectedChange)
            #expect(actualSecondChange == expectedSecondChange)
            #expect(actualSummaries == expectedSummaries)
            #expect(actualLeft == expectedLeft)
        }
    }
}
