import Afluent
import AfluentTesting
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
import LocationService
import MigraineLog
import MigraineLogging
import MigraineRiskService
import Mockable
import PressureHistory
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import PressureUnits

// A migraine logged on Home whose save fails after the person left: RootView shows what
// `lostMigraines` holds. See HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewLostEntryTests {
    // The screen is hosted in a view that takes it away while the save waits at its gate, as the bar
    // does when the person goes to History. The gate opens once the screen is gone.
    @Test func aSaveThatFailsOnceTheScreenIsLeftIsLostRatherThanDropped() async throws {
        final class Presence: ObservableObject {
            @Published var isShown = true
        }
        struct Host: View {
            let screen: HomeView
            @ObservedObject var presence: Presence
            let onDisappear: () -> Void

            var body: some View {
                if presence.isShown {
                    screen.onDisappear(perform: onDisappear)
                }
            }
        }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                // The save of the migraine runs until the test lets it end, in a failure.
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let appended = LockIsolated([MigraineEntry]())
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask {
                            appended.withValue { $0.append(entry) }
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            throw MigraineLogError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewLostEntryTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()

                let presence = Presence()
                let sut = HomeView()
                let host = Host(screen: sut, presence: presence) { disappeared.yield() }
                try await ViewHosting.host(host) {
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await saveStarted.execute()
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    try releaseSave.send()
                }
                let lost = Container.lostMigraines()
                try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }
                let expected = appended.value

                #expect(expected.count == 1)
                #expect(lost.entries.map(\.entry) == expected)
                #expect(lost.entries.map(\.change) == [.save])
                #expect(lost.entries.map(\.standing) == [.failed])
                verify(healthService).save(.any).called(.never)
            }
        }
    }

    // The card saves it over Home, which didn't log it, so nothing else tells Home the log changed.
    @Test func aLostEntrySavedFromTheCardHasTheRiskWorkedOutAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewLostEntryTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // No risk arrives; each time one is asked for is counted.
                let asked = LockIsolated(0)
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    asked.withValue { $0 += 1 }
                    return AsyncStream { $0.finish() }
                }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()

                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000))
                let records = HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals())
                let lost = Container.lostMigraines()
                MigraineLogState.failed(entry).abandon(
                    health: healthService, records: records, lost: lost, queue: Container.healthWriteQueue()
                )
                // As the screen shows, and once it is saved.
                let expectedAsked = 2

                let sut = HomeView()
                try await ViewHosting.host(sut) {
                    _ = try await started.execute()
                    try await wait(until: asked.value > 0, timeout: .seconds(5))
                    let work = lost.retry(
                        LostMigraine.Identifier(of: .save, to: entry),
                        log: migraineLog, health: healthService, records: records, queue: Container.healthWriteQueue()
                    )
                    _ = await work?.value
                    try await wait(until: asked.value > 1, timeout: .seconds(5))
                }
                let actualAsked = asked.value

                #expect(lost.changeCount == 1)
                #expect(actualAsked == expectedAsked)
            }
        }
    }
}
