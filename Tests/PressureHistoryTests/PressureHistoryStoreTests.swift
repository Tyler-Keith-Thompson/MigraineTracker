import Afluent
import BarometerService
import DependencyInjection
import Foundation
import PressureHistory
import Testing

// The default store, kept in memory, so these tests write no files.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryStoreTests {
    @Test func aStoreWithNoReadingsGivesBackNone() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 1_000))
            let expected: [PressureReading] = []

            let sut = Container.pressureHistoryStore()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func oneAppendedReadingComesBack() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 101.325, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                source: .barometer
            )
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_600_000_000), end: Date(timeIntervalSince1970: 1_800_000_000))
            let expected = [reading]

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func readingsAppendedOutOfOrderComeBackOldestFirst() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 101.2, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 30),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 100.8, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 10),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 20),
                    source: .barometer
                )
            ]
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 100))
            let expected: [Double] = [100.8, 101.0, 101.2]

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual.map { $0.pressure.converted(to: .kilopascals).value } == expected)
        }
    }

    @Test func appendsAccumulate() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let first = PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer
            )
            let second = PressureReading(
                pressure: Measurement(value: 101.1, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 2),
                source: .barometer
            )
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 10))
            let expected = [first, second]

            let sut = Container.pressureHistoryStore()
            try await sut.append([first]).execute()
            try await sut.append([second]).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aDuplicateReadingIsKeptTwice() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 5),
                source: .barometer
            )
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 10))
            let expected = [reading, reading]

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            try await sut.append([reading]).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func appendingNoReadingsKeepsNothing() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [PressureReading] = []

            let sut = Container.pressureHistoryStore()
            try await sut.append([]).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aRangeGivesBackOnlyTheReadingsInsideIt() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let readings = [5, 9, 10, 15, 20, 21, 30].map { second in
                PressureReading(
                    pressure: Measurement(value: 100 + Double(second) / 100, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: Double(second)),
                    source: .barometer
                )
            }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 10), end: Date(timeIntervalSince1970: 20))
            let expected: [Date] = [10, 15, 20].map { Date(timeIntervalSince1970: $0) }

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual.map(\.timestamp) == expected)
        }
    }

    @Test func aReadingAtTheStartOfTheRangeIsInsideIt() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 10),
                source: .barometer
            )
            let interval = DateInterval(start: Date(timeIntervalSince1970: 10), end: Date(timeIntervalSince1970: 20))
            let expected = [reading]

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aReadingAtTheEndOfTheRangeIsInsideIt() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 20),
                source: .barometer
            )
            let interval = DateInterval(start: Date(timeIntervalSince1970: 10), end: Date(timeIntervalSince1970: 20))
            let expected = [reading]

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func readingsJustOutsideTheRangeAreLeftOut() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let start = Date(timeIntervalSince1970: 10)
            let end = Date(timeIntervalSince1970: 20)
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 101.0, unit: .kilopascals),
                    timestamp: start.addingTimeInterval(-0.001),
                    source: .barometer
                ),
                PressureReading(pressure: Measurement(value: 101.1, unit: .kilopascals), timestamp: end.addingTimeInterval(0.001), source: .barometer)
            ]
            let interval = DateInterval(start: start, end: end)
            let expected: [PressureReading] = []

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func anEmptyRangeGivesBackOnlyTheReadingsTakenAtItsOneMoment() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let moment = Date(timeIntervalSince1970: 10)
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 100.9, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 9),
                    source: .barometer
                ),
                PressureReading(pressure: Measurement(value: 101.0, unit: .kilopascals), timestamp: moment, source: .barometer),
                PressureReading(
                    pressure: Measurement(value: 101.1, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 11),
                    source: .barometer
                )
            ]
            let interval = DateInterval(start: moment, duration: 0)
            let expected = [readings[1]]

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aReadingAtTheEndOfTimeComesBackFromARangeReachingIt() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 101.2, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: .infinity),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 0),
                    source: .barometer
                )
            ]
            let interval = DateInterval(start: .distantPast, end: Date(timeIntervalSince1970: .infinity))
            let expected = [readings[1], readings[0]]

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // A range can't run from the start of time to anywhere later: DateInterval's end is its start
    // plus its duration, and minus infinity plus infinity is NaN.
    @Test func aReadingAtTheStartOfTimeComesBackFromTheRangeAtThatMoment() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 100.8, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: -.infinity),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 0),
                    source: .barometer
                )
            ]
            let interval = DateInterval(start: Date(timeIntervalSince1970: -.infinity), duration: 0)
            let expected = [readings[0]]

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aReadingWithNoValidTimeIsKeptAndFallsInNoRange() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 101.2, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: .nan),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 0),
                    source: .barometer
                )
            ]
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [readings[1]]

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aReadingKeepsItsPressureTimestampAndSource() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 99.87654321, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_712_345_678.123_456),
                source: .barometer
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedKilopascals = 99.87654321
            let expectedTimestamp = Date(timeIntervalSince1970: 1_712_345_678.123_456)
            let expectedSource = PressureSource.barometer

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let actual = try #require(try await sut.readings(in: interval).execute().first)

            #expect(actual.pressure.converted(to: .kilopascals).value == expectedKilopascals)
            #expect(actual.timestamp == expectedTimestamp)
            #expect(actual.source == expectedSource)
        }
    }

    @Test func aWeatherReadingKeepsItsSource() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 101.2, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_712_345_678),
                source: .weather
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = PressureSource.weather

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let actual = try #require(try await sut.readings(in: interval).execute().first).source

            #expect(actual == expected)
        }
    }

    // The forecast between two measured readings, so a refusal of the forecast alone, or of the
    // readings after it, would keep one of them.
    @Test func aListHoldingAForecastThrowsForecastNotKeptAndKeepsNoneOfIt() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_206_400),
                    source: .weather
                ),
                PressureReading(
                    pressure: Measurement(value: 1_008, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_210_000),
                    source: .forecast
                ),
                PressureReading(
                    pressure: Measurement(value: 850, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_206_460),
                    source: .barometer
                )
            ]
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [PressureReading] = []

            let sut = Container.pressureHistoryStore()
            await #expect(throws: PressureHistoryError.forecastNotKept) { try await sut.append(readings).execute() }
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aPressureInAnotherUnitIsKeptAsTheSamePressure() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 1_013.25, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = 101.325

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let actual = try #require(try await sut.readings(in: interval).execute().first)

            #expect(abs(actual.pressure.converted(to: .kilopascals).value - expected) < 1e-9)
        }
    }

    // An eager append would keep the reading once on its own and again when executed. The extra
    // read after execute() goes through the same model actor, so an eager run that started first
    // has finished before the final read.
    @Test func nothingRunsUntilTheWorkIsExecuted() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedBefore: [PressureReading] = []
            let expectedAfter = [reading]

            let sut = Container.pressureHistoryStore()
            let work = sut.append([reading])
            let actualBefore = try await sut.readings(in: interval).execute()
            try await work.execute()
            _ = try await sut.readings(in: interval).execute()
            let actualAfter = try await sut.readings(in: interval).execute()

            #expect(actualBefore == expectedBefore)
            #expect(actualAfter == expectedAfter)
        }
    }

    @Test func anAppendCancelledBeforeItRunsThrowsCancellationErrorAndKeepsNothing() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [PressureReading] = []

            var actualError: (any Error)?

            let sut = Container.pressureHistoryStore()
            let work = sut.append([reading])
            work.cancel()
            do {
                try await work.execute()
            } catch {
                actualError = error
            }
            let actual = try await sut.readings(in: interval).execute()

            #expect(actualError is CancellationError)
            #expect(actual == expected)
        }
    }

    @Test func everyResolutionInAContainerSharesOneStore() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [reading]

            try await Container.pressureHistoryStore().append([reading]).execute()
            let sut = Container.pressureHistoryStore()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func theDefaultStoreKeepsItsReadingsInMemoryAlone() async throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected: [PressureReading] = []
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append([reading]).execute()
        }

        let actual = try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            return try await sut.readings(in: interval).execute()
        }

        #expect(actual == expected)
    }
}
