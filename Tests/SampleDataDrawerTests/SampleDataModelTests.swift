import Afluent
import BarometerService
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import PressureHistory
import SampleData
@testable import SampleDataDrawer
import Testing

// The model's seeding and clearing, through the real stores kept in memory (`useProduction()`);
// only the clock, and a store a test makes fail, are mocks. No test hosts a view: a job runs to its
// end with none. Main actor, as the model is.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SampleDataModelTests {
    @Test func aSeedingWithNoViewShowingItKeepsAWeeksReadingsAndMigrainesAndCompactsTheHistory() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_379_200 + 1_234)
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let everything = DateInterval(start: .distantPast, end: .distantFuture)
            let week = SampleWeek(endingAt: now, seed: SampleDataModel.seed)
            // A second weather reading at the week's first hour, which compaction leaves one of.
            let duplicate = PressureReading(
                pressure: Measurement(value: 1_000, unit: .hectopascals),
                timestamp: try #require(week.weather.first?.timestamp),
                source: .weather
            )
            try await Container.pressureHistoryStore().append([duplicate]).execute()
            let expectedWeather = 168
            let expectedBarometer = 180
            let expectedStarts = week.migraineStarts
            let expectedStatus = SampleDataStatus.seeded(readings: 348, migraines: 3)

            let sut = SampleDataModel()
            await sut.seed().value
            let readings = try await Container.pressureHistoryStore().readings(in: everything).execute()
            let actualStarts = try await Container.migraineLogStore().entries(in: everything).execute().map(\.start)

            #expect(readings.count { $0.source == .weather } == expectedWeather)
            #expect(readings.count { $0.source == .barometer } == expectedBarometer)
            #expect(actualStarts == expectedStarts)
            #expect(sut.status == expectedStatus)
        }
    }

    @Test func aSeedingShowsSeedingUntilItEnds() async {
        await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            let expected = SampleDataStatus.seeding

            let sut = SampleDataModel()
            let job = sut.seed()
            let actual = sut.status
            await job.value

            #expect(actual == expected)
        }
    }

    // Both calls come before the first job can run, since neither suspends the main actor; a second
    // seeding would log six migraines.
    @Test func aSeedingOrClearingAskedForWhileASeedingRunsIsIgnored() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            let everything = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedMigraines = 3
            let expectedReadings = 348
            let expectedStatus = SampleDataStatus.seeded(readings: 348, migraines: 3)

            let sut = SampleDataModel()
            let first = sut.seed()
            let second = sut.seed()
            let third = sut.clear()
            await first.value
            await second.value
            await third.value
            let actualMigraines = try await Container.migraineLogStore().entries(in: everything).execute().count
            let actualReadings = try await Container.pressureHistoryStore().readings(in: everything).execute().count

            #expect(actualMigraines == expectedMigraines)
            #expect(actualReadings == expectedReadings)
            #expect(sut.status == expectedStatus)
        }
    }

    // The history is compacted after each seeding, so a second one over the same minutes leaves one
    // reading of each source a minute; the log keeps every migraine, as it keeps every entry.
    @Test func seedingAgainOnceTheFirstEndsKeepsOneReadingOfEachSourceAMinuteAndEveryMigraine() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200 + 1_234))
            Container.migraineLogClock.register { clock }
            let everything = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedReadings = 348
            let expectedMigraines = 6

            let sut = SampleDataModel()
            await sut.seed().value
            await sut.seed().value
            let actualReadings = try await Container.pressureHistoryStore().readings(in: everything).execute().count
            let actualMigraines = try await Container.migraineLogStore().entries(in: everything).execute().count

            #expect(actualReadings == expectedReadings)
            #expect(actualMigraines == expectedMigraines)
        }
    }

    @Test func clearingRemovesEveryReadingAndEveryMigraine() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            let everything = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedReadings: [PressureReading] = []
            let expectedMigraines: [MigraineEntry] = []
            let expectedStatus = SampleDataStatus.cleared

            let sut = SampleDataModel()
            await sut.seed().value
            await sut.clear().value
            let actualReadings = try await Container.pressureHistoryStore().readings(in: everything).execute()
            let actualMigraines = try await Container.migraineLogStore().entries(in: everything).execute()

            #expect(actualReadings == expectedReadings)
            #expect(actualMigraines == expectedMigraines)
            #expect(sut.status == expectedStatus)
        }
    }

    @Test func aHistoryThatCannotBeWrittenFailsTheSeedingAndLogsNoMigraine() async throws {
        try await withTestContainer {
            let history = MockPressureHistoryStore()
            given(history).append(.any).willProduce { _ in
                DeferredTask { throw PressureHistoryError.cannotSave }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            let everything = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedStatus = SampleDataStatus.seedingFailed
            let expectedMigraines: [MigraineEntry] = []

            let sut = SampleDataModel()
            await sut.seed().value
            let actualMigraines = try await Container.migraineLogStore().entries(in: everything).execute()

            #expect(sut.status == expectedStatus)
            #expect(actualMigraines == expectedMigraines)
        }
    }

    @Test func aHistoryThatCannotBeClearedFailsTheClearingAndKeepsTheMigraines() async throws {
        try await withTestContainer {
            let history = MockPressureHistoryStore()
            given(history).removeAll().willProduce {
                DeferredTask { throw PressureHistoryError.cannotSave }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.useProduction()
            let clock = MockWallClock()
            Container.migraineLogClock.register { clock }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_379_200))
            let everything = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedStatus = SampleDataStatus.clearingFailed
            let expectedMigraines = [entry]
            try await Container.migraineLogStore().append(entry).execute()

            let sut = SampleDataModel()
            await sut.clear().value
            let actualMigraines = try await Container.migraineLogStore().entries(in: everything).execute()

            #expect(sut.status == expectedStatus)
            #expect(actualMigraines == expectedMigraines)
        }
    }

    @Test func aLogThatCannotBeClearedFailsTheClearing() async {
        await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let log = MockMigraineLogStore()
            given(log).removeAll().willProduce {
                DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork()
            }
            Container.migraineLogStore.register { log }
            let clock = MockWallClock()
            Container.migraineLogClock.register { clock }
            let expected = SampleDataStatus.clearingFailed

            let sut = SampleDataModel()
            await sut.clear().value

            #expect(sut.status == expected)
        }
    }
}
