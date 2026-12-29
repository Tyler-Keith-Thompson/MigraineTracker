import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import PressureHistory
import PressureTimelineModule
import PressureUnits
import SwiftUI
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// Changing the time of a migraine just added on History, or what came before it, when the screen has gone or
// moved on by the end: RootView shows what `lostMigraines` holds.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewLostAddedEditTests {
    // Leaving keeps the migraine and copies it to Health as it was, so its copy moves with it when the change is made.
    @Test(arguments: [nil, MigraineLogError.cannotSave])
    func changingTheTimeOfAMigraineJustAddedOnceTheScreenIsGoneIsLostOnlyWhenItFails(error: MigraineLogError?) async throws {
        final class Presence: ObservableObject {
            @Published var isShown = true
        }
        struct Host: View {
            let screen: HistoryView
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
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let changeStarted = SingleValueSubject<Void>()
                let releaseChange = SingleValueSubject<Void>()
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    // Held at a gate the test opens, so the screen goes away mid-change.
                    .updateStart(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask {
                            try? changeStarted.send()
                            try await releaseChange.execute()
                            if let error { throw error }
                        }.eraseToAnyUnitOfWork()
                    }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let picked = Date(timeIntervalSince1970: 1_797_345_900)
                let writes = Mutex([String]())
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask { writes.withLock { $0.append(entry.start == picked ? "save moved" : "save") } }.eraseToAnyUnitOfWork()
                    }
                    .delete(.any).willProduce { _ in DeferredTask { writes.withLock { $0.append("delete") } }.eraseToAnyUnitOfWork() }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                try await Container.pressureHistoryStore().append(weather).execute()
                let expectedStarts = error == nil ? [] : [twoPM]
                let expectedChanges: [LostMigraine.Change] = error == nil ? [] : [.edit(.start(picked))]
                let expectedWrites = error == nil ? ["save", "delete", "save moved"] : ["save"]
                let presence = Presence()

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, presence: presence) { disappeared.yield() }
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(host) {
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "changeAddedMigraineTime").button().tap()
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker().select(date: picked)
                    }
                    // What went to Health before is the catch-up's.
                    try await Container.healthWriteQueue().enqueue { writes.withLock { $0 = [] } }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                    }
                    try await changeStarted.execute()
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    try releaseChange.send()
                }
                let lost = Container.lostMigraines()
                try await wait(until: !lost.entries.isEmpty || lost.changeCount == 1, timeout: .seconds(5))
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }

                #expect(lost.entries.map(\.entry.start) == expectedStarts)
                #expect(lost.entries.map(\.change) == expectedChanges)
                #expect(writes.withLock { $0 } == expectedWrites)
                // Said when it was added alone; the card says it when it wasn't moved.
                verify(announcements).announce(.any).called(.once)
            }
        }
    }

    // The toggles go with Undo, so their end shows nowhere; once the migraine is gone nothing is left to tell.
    @Test(arguments: [nil, MigraineLogError.cannotSave])
    func triggersThatFailAfterUndoIsTappedAreLostOnlyWhileTheMigraineStays(removalError: MigraineLogError?) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let removalStarted = SingleValueSubject<Void>()
                let releaseRemoval = SingleValueSubject<Void>()
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    // Each held at a gate the test opens, so the triggers' save ends while the removal runs.
                    .updateTriggers(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask {
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            throw MigraineLogError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { _ in
                        DeferredTask {
                            try? removalStarted.send()
                            try await releaseRemoval.execute()
                            if let removalError { throw removalError }
                        }.eraseToAnyUnitOfWork()
                    }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                let expected: [LostMigraine.Change] = removalError == nil ? [] : [.edit(.triggers(Triggers([.stress])))]
                let expectedWords = removalError == nil ? "Migraine removed" : "wasn't removed"
                let lost = Container.lostMigraines()

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(host) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in try view.find(button: "Stress").tap() }) != nil,
                        timeout: .seconds(5)
                    )
                    try await saveStarted.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine").button().tap()
                    }
                    try await removalStarted.execute()
                    try releaseSave.send()
                    try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                    try releaseRemoval.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(ViewType.Text.self, where: { try $0.string().contains(expectedWords) })
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }

                #expect(lost.entries.map(\.change) == expected)
            }
        }
    }
}
