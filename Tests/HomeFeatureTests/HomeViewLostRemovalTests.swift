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

// A migraine taken back on Home whose removal fails after the person left: RootView shows what
// `lostMigraines` holds. See HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewLostRemovalTests {
    // The screen is hosted in a view that takes it away while the removal waits at its gate, as the bar
    // does when the person goes to History. The gate opens once the screen is gone.
    @Test func anUndoThatFailsOnceTheScreenIsLeftIsLostRatherThanDropped() async throws {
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
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let asked = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                given(migraineLog)
                    .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { _ in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewLostRemovalTests.\(UUID().uuidString)"))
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let presence = Presence()

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, presence: presence) { disappeared.yield() }
                try await ViewHosting.host(host) {
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Undo").tap()
                    }
                    try await asked.execute()
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    try release.send()
                }
                let lost = Container.lostMigraines()
                try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }
                let expectedStarts = [Date(timeIntervalSince1970: 1_797_349_320)]

                #expect(lost.entries.map(\.entry.start) == expectedStarts)
                #expect(lost.entries.map(\.change) == [.removal])
                #expect(lost.entries.map(\.standing) == [.failed])
                verify(migraineLog).remove(.any).called(.once)
                // Still in the log, so Health has it too.
                verify(healthService)
                    .save(.any).called(.once)
                    .delete(.any).called(.never)
                // The card says it, once.
                verify(announcements).announce(.value("Your migraine wasn't removed. You can delete it in History.")).called(.never)
            }
        }
    }

    // A view that keeps its screens brings this one back as it was left. Said there too, or removed again
    // there, the failure would be told twice.
    @Test func anUndoStillRunningWhenHomeIsShownAgainIsToldOnceByTheCardWhenItFails() async throws {
        final class Selection: ObservableObject {
            @Published var tab = 0
        }
        struct Host: View {
            let screen: HomeView
            @ObservedObject var selection: Selection
            let onAppear: () -> Void
            let onDisappear: () -> Void

            var body: some View {
                TabView(selection: $selection.tab) {
                    screen
                        .onAppear(perform: onAppear)
                        .onDisappear(perform: onDisappear)
                        .tag(0)
                    Text("Elsewhere").tag(1)
                }
            }
        }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let asked = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let (appearances, appeared) = AsyncStream.makeStream(of: Void.self)
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                    // Held at a gate the test opens, so Home goes and comes back while it runs.
                    .remove(.any).willProduce { _ in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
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
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                // Never advanced, so Undo's time never runs out.
                let undoClock = TestClock()
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewLostRemovalTests.\(UUID().uuidString)"))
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let selection = Selection()
                let words = "Migraine logged at 3:42\u{202F}PM"
                let lost = Container.lostMigraines()
                var saidOnTheScreen = true
                var canLogAgain = false

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, selection: selection, onAppear: { appeared.yield() }, onDisappear: { disappeared.yield() })
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(host) {
                    var appearancesIterator = appearances.makeAsyncIterator()
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    try #require(await appearancesIterator.next())
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in try view.find(button: "Undo").tap() }
                    try await asked.execute()
                    selection.tab = 1
                    try #require(await disappearancesIterator.next())
                    selection.tab = 0
                    try #require(await appearancesIterator.next())
                    try await sut.inspection.inspect { _ in }
                    try release.send()
                    try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        saidOnTheScreen = (try? view.find(ViewType.Text.self, where: { try $0.string().contains("wasn't removed") })) != nil
                        canLogAgain = try !view.find(button: "I have a migraine").isDisabled()
                    }
                }
                try await Container.healthWriteQueue().enqueue { }

                #expect(lost.entries.map(\.change) == [.removal])
                #expect(lost.entries.map(\.standing) == [.failed])
                #expect(!saidOnTheScreen)
                #expect(canLogAgain)
                // Coming back starts no second removal.
                verify(migraineLog).remove(.any).called(.once)
                // That it was logged, and nothing of the removal.
                verify(announcements).announce(.any).called(.once)
            }
        }
    }

    // The card removes it over Home, which didn't, so nothing else tells Home the log changed.
    @Test func anEntryRemovedFromTheCardHasTheRiskWorkedOutAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewLostRemovalTests.\(UUID().uuidString)"))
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
                MigraineLogState.notRemoved(entry).abandon(
                    health: healthService, records: records, lost: lost, queue: Container.healthWriteQueue()
                )
                // As the screen shows, and once it is removed.
                let expectedAsked = 2

                let sut = HomeView()
                try await ViewHosting.host(sut) {
                    _ = try await started.execute()
                    try await wait(until: asked.value > 0, timeout: .seconds(5))
                    let work = lost.retry(
                        LostMigraine.Identifier(of: .removal, to: entry),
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
