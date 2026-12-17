import Afluent
import BarometerService
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import PressureHistory
import Testing
@testable import MigraineRiskService

// The alert record when the store fails, and the queue that orders every risk. Times count from
// 2026-12-16 00:00 UTC; the weather falls 6 hPa in the day to 24:00, and the risk is asked for at
// 24:20, so the rule gives a high risk.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceAlertRecordTests {
    // A model kept under a lost key can never be read or replaced: the service remembers the record
    // itself, so the second high risk isn't notified again.
    @Test func aStoreThatCanNeverKeepTheRecordStillNotifiesOnceWhileTheRiskStaysHigh() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]).execute()
            let store = MockMigraineModelStore()
            given(store).model().willProduce { DeferredTask { throw MigraineModelStoreError.missingDataKey }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask { throw MigraineModelStoreError.missingDataKey }.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected: [RiskLevel?] = [.high, .high]

            let sut = Container.migraineRiskService()
            let actual = [try await sut.assessment().execute().level, try await sut.assessment().execute().level]

            #expect(actual == expected)
            verify(notifications).post(.any).called(.once)
            verify(store).keep(.any).called(2)
        }
    }

    // Before the first unlock the record can't be read and may say an alert went out an hour ago:
    // nothing is notified, and nothing is kept over it.
    @Test func aRecordThatCannotBeReadForNowAndNoneRememberedNotifiesNothingAndKeepsNothing() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]).execute()
            let store = MockMigraineModelStore()
            given(store).model().willProduce { DeferredTask { throw MigraineModelStoreError.cannotRead }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected = RiskLevel.high

            let sut = Container.migraineRiskService()
            let actual = try await sut.assessment().execute().level

            #expect(actual == expected)
            verify(notifications).post(.any).called(.never)
            verify(store).keep(.any).called(.never)
        }
    }

    @Test func aRecordThatCannotBeReadForNowIsNotReplacedWhenThereIsNoRiskToTell() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let store = MockMigraineModelStore()
            given(store).model().willProduce { DeferredTask { throw MigraineModelStoreError.dataKeyUnavailable }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessment.noRecentWeather

            let sut = Container.migraineRiskService()
            let actual = try await sut.assessment().execute()

            #expect(actual == expected)
            verify(store).keep(.any).called(.never)
        }
    }

    // The first post waits on a gate the test opens once it is made; the second assessment, asked
    // for meanwhile, waits in the queue, and then finds the record of the first.
    @Test func twoRisksAskedForAtOnceNotifyOnce() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            Container.migraineLogClock.register { clock }
            let posted = SingleValueSubject<Void>()
            let release = SingleValueSubject<Void>()
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in
                DeferredTask {
                    try? posted.send()
                    try await release.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.migraineRiskNotifications.register { notifications }
            let expected: [RiskLevel?] = [.high, .high]
            let sut = Container.migraineRiskService()

            let first = Task { try await sut.assessment().execute() }
            let second = Task { try await sut.assessment().execute() }
            try await posted.execute()
            try release.send()
            let actual = [try await first.value.level, try await second.value.level]

            #expect(actual == expected)
            verify(notifications).post(.any).called(.once)
        }
    }

    // An assessment already in the queue reads the log before the person logs a migraine; a stream
    // asked for after it gives its own risk, of one migraine, not the one before it, of none.
    @Test func aStreamsFirstRiskIsItsOwnNotOneQueuedBeforeIt() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]).execute()
            let reading = SingleValueSubject<Void>()
            let release = SingleValueSubject<Void>()
            let logged = MigraineEntry(start: midnight.addingTimeInterval(3_600))
            let migraineLog = MockMigraineLogStore()
            given(migraineLog)
                .entries(in: .any).willProduce { _ in
                    DeferredTask {
                        try? reading.send()
                        try await release.execute()
                        return [MigraineEntry]()
                    }
                    .eraseToAnyUnitOfWork()
                }
                .entries(in: .any).willProduce { _ in DeferredTask { [logged] }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { migraineLog }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected = RiskAssessment.risk(MigraineRisk(level: .high, basis: .pressureDropRule, migrainesLogged: 1))
            let sut = Container.migraineRiskService()
            let queued = Task { try await sut.assessment().execute() }
            try await reading.execute()

            var risks = sut.risks().makeAsyncIterator()
            try release.send()
            let actual = await risks.next()
            _ = try await queued.value

            #expect(actual == expected)
        }
    }

    @Test func anAssessmentGivesTheRiskAndTellsEveryStream() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessment.risk(MigraineRisk(level: .low, basis: .pressureDropRule, migrainesLogged: 0))
            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            let actual = try await sut.assessment().execute()
            let actualTold = await risks.next()

            #expect(actual == expected)
            #expect(actualTold == expected)
        }
    }
}
