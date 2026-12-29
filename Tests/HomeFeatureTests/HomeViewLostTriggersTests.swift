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

// What came before an entry logged on Home, saved after the person left or moved on: RootView shows what
// `lostMigraines` holds. See HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewLostTriggersTests {
    // The screen is hosted in a view that takes it away while the save waits at its gate, as the bar
    // does when the person goes to History. The gate opens once the screen is gone.
    @Test(arguments: [nil, MigraineLogError.cannotSave])
    func triggersSavedOnceTheScreenIsLeftAreLostOnlyWhenTheyFail(error: MigraineLogError?) async throws {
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
                    .updateTriggers(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            if let error { throw error }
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
                        until: (try? await inspection.inspect { view in try view.find(button: "Stress").tap() }) != nil,
                        timeout: .seconds(5)
                    )
                    try await asked.execute()
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    try release.send()
                }
                let lost = Container.lostMigraines()
                try await wait(until: !lost.entries.isEmpty || lost.changeCount == 1, timeout: .seconds(5))
                let expectedStarts = error == nil ? [] : [Date(timeIntervalSince1970: 1_797_349_320)]
                let expectedChanges: [LostMigraine.Change] = error == nil ? [] : [.edit(.triggers(Triggers([.stress])))]

                #expect(lost.entries.map(\.entry.start) == expectedStarts)
                #expect(lost.entries.map(\.change) == expectedChanges)
                #expect(lost.entries.allSatisfy { $0.standing == .failed })
                verify(migraineLog).updateTriggers(of: .any, to: .any).called(.once)
                // The card says it, once.
                verify(announcements).announce(.value("That wasn't saved. Try again.")).called(.never)
            }
        }
    }

    // The toggles are the last entry's alone, so an earlier one's end shows nowhere, and once Undo has taken
    // the entry away nothing is left to tell.
    @Test(arguments: ["Undo", "Log another kind of pain"])
    func triggersThatFailOnceHomeHasMovedOnAreLostUnlessTheEntryIsGone(button: String) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let asked = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let removalStarted = SingleValueSubject<Void>()
                let releaseRemoval = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                given(migraineLog)
                    .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { _ in
                        DeferredTask {
                            try? removalStarted.send()
                            try await releaseRemoval.execute()
                        }.eraseToAnyUnitOfWork()
                    }
                    .updateTriggers(of: .any, to: .any).willProduce { _, _ in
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
                let lost = Container.lostMigraines()
                let expected: [LostMigraine.Change] = button == "Undo" ? [] : [.edit(.triggers(Triggers([.stress])))]
                var lostOnceFailed = [LostMigraine.Change]()

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in try view.find(button: "Stress").tap() }) != nil,
                        timeout: .seconds(5)
                    )
                    try await asked.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: button).tap()
                    }
                    if button == "Undo" {
                        try await removalStarted.execute()
                    } else {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Back pain").tap()
                        }
                        // The toggles are the back pain's now, and on.
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                guard try !view.find(button: "Stress").isDisabled() else { throw CancellationError() }
                            }) != nil,
                            timeout: .seconds(5)
                        )
                    }
                    try release.send()
                    try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                    lostOnceFailed = lost.entries.map(\.change)
                    if button == "Undo" {
                        try releaseRemoval.send()
                        try await wait(
                            until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine removed") }) != nil,
                            timeout: .seconds(5)
                        )
                    }
                }

                #expect(lostOnceFailed == [.edit(.triggers(Triggers([.stress])))])
                #expect(lost.entries.map(\.change) == expected)
            }
        }
    }
}
