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

// See HistoryViewTests.swift for withMainSerialExecutor and the inspection polls.
//
// Health's catch-up when the screen shows waits on the shared Health queue behind a slow save, and
// the person adds a migraine at 2 PM before it runs: the catch-up must leave that one to Undo. The
// pressure history is the real one, in memory, as in HistoryViewAddMigraineTests.swift; the log is a
// mock over a list the test holds, with one migraine at 3:30 PM; Health is a mock whose noon save
// waits for the test, and the person has been asked, so the catch-up writes what it finds. The wall
// clock is a mock at 3:52 PM; Undo's time is a TestClock the test advances.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewCatchUpTests {
    @Test func aMigraineAddedWhileTheCatchUpWaitsIsntSentToHealthAndUndoKeepsItOut() async throws {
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
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0.removeAll { $0.id == entry.id } } }.eraseToAnyUnitOfWork()
                    }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                // A migraine kept on Home at noon, whose save holds the Health queue until the test
                // releases it, so the screen's catch-up waits behind it.
                let noon = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_336_000))
                let release = SingleValueSubject<Void>()
                let saves = Mutex<[Date]>([])
                let deleted = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            if entry.id == noon.id {
                                try await release.execute()
                            }
                            saves.withLock { $0.append(entry.start) }
                        }.eraseToAnyUnitOfWork()
                    }
                    .delete(.any).willProduce { entry in
                        DeferredTask { try? deleted.send(entry) }.eraseToAnyUnitOfWork()
                    }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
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
                Container.historyClock.register { AnyClock(undoClock) }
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
                let queue = Container.healthWriteQueue()
                // Kept on Home, which recorded it as not kept before it saved it.
                Container.unkeptMigraines().insert(noon)
                HealthSync.save(
                    noon, to: healthService,
                    records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()), on: queue
                )
                let words = "Migraine added at 2:00\u{202F}PM"
                // The noon migraine once released, then the 3:30 PM one the catch-up finds, and not the
                // 2 PM one Undo still shows for.
                let expectedSaves = [noon.start, Date(timeIntervalSince1970: 1_797_348_600)]
                let expectedWords = "Migraine removed"
                var actualSavesBeforeUndoEnds: [Date]?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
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
                            _ = try view.find(text: words)
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try release.send()
                    // The catch-up queued behind the noon save has run once this later job does.
                    try await queue.enqueue { }
                    actualSavesBeforeUndoEnds = saves.withLock { $0 }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let actualDeleted = try await deleted.execute()
                // A save asked for before this job would have run by the time it does.
                try await queue.enqueue { }

                #expect(actualSavesBeforeUndoEnds == expectedSaves)
                #expect(actualDeleted.start == twoPM)
                verify(healthService).save(.matching { $0.start == twoPM }).called(.never)
            }
        }
    }

    @Test func aMigraineAddedWhileTheCatchUpWaitsGoesToHealthOnceUndosTenSecondsRunOut() async throws {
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
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0.removeAll { $0.id == entry.id } } }.eraseToAnyUnitOfWork()
                    }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                // A migraine kept on Home at noon, whose save holds the Health queue until the test
                // releases it, so the screen's catch-up waits behind it.
                let noon = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_336_000))
                let release = SingleValueSubject<Void>()
                let saves = Mutex<[Date]>([])
                let saved = SingleValueSubject<MigraineEntry>()
                let deleted = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            if entry.id == noon.id {
                                try await release.execute()
                            }
                            saves.withLock { $0.append(entry.start) }
                            if entry.start == twoPM {
                                try? saved.send(entry)
                            }
                        }.eraseToAnyUnitOfWork()
                    }
                    .delete(.any).willProduce { entry in
                        DeferredTask { try? deleted.send(entry) }.eraseToAnyUnitOfWork()
                    }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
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
                Container.historyClock.register { AnyClock(undoClock) }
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
                let queue = Container.healthWriteQueue()
                // Kept on Home, which recorded it as not kept before it saved it.
                Container.unkeptMigraines().insert(noon)
                HealthSync.save(
                    noon, to: healthService,
                    records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()), on: queue
                )
                let words = "Migraine added at 2:00\u{202F}PM"
                // The noon migraine once released, then the 3:30 PM one the catch-up finds, and not the
                // 2 PM one Undo still shows for.
                let expectedSaves = [noon.start, Date(timeIntervalSince1970: 1_797_348_600)]
                var actualSavesBeforeUndoEnds: [Date]?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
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
                            _ = try view.find(text: words)
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try release.send()
                    // The catch-up queued behind the noon save has run once this later job does.
                    try await queue.enqueue { }
                    actualSavesBeforeUndoEnds = saves.withLock { $0 }
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: .seconds(10))
                    _ = try await saved.execute()
                }
                // Another save of it asked for before this job would have run by the time it does.
                try await queue.enqueue { }

                #expect(actualSavesBeforeUndoEnds == expectedSaves)
                verify(healthService).save(.matching { $0.start == twoPM }).called(.once)
            }
        }
    }

    // Home shows as History goes away, and its catch-up is queued before History lets go of the
    // migraine Undo was offered for. The catch-up runs before that migraine's own save, finds it still
    // in the record and leaves it to the save, so Health gets it once rather than twice or never.
    @Test func aCatchUpHomeQueuesAsHistoryGoesAwayLeavesTheMigraineHistoryKeptToItsOneSave() async throws {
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
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                // The person has been asked, so the screen showing first copies the 3:30 PM migraine
                // already logged, which the test waits for before adding another.
                let caughtUp = SingleValueSubject<Void>()
                let saved = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            if entry.start == twoPM {
                                try? saved.send(entry)
                            } else {
                                try? caughtUp.send()
                            }
                        }.eraseToAnyUnitOfWork()
                    }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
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
                // Never advanced, so Undo's time never runs out.
                Container.historyClock.register { AnyClock(undoClock) }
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
                let words = "Migraine added at 2:00\u{202F}PM"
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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: caughtUp.isCompleted, timeout: .seconds(5))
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
                            _ = try view.find(text: words)
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    // Held, so both the catch-up and the save wait until History has let go.
                    let queue = Container.healthWriteQueue()
                    let hold = SingleValueSubject<Void>()
                    queue.enqueueWithoutWaiting { try? await hold.execute() }
                    let laterClock = MockWallClock()
                    given(laterClock).now.willReturn(now.addingTimeInterval(60))
                    let record = Container.unkeptMigraines()
                    HealthSync.catchUp(
                        migraineLog: migraineLog, health: healthService, clock: laterClock,
                        records: HealthSyncRecords(unkept: record, removals: Container.pendingHealthRemovals()), on: queue
                    )
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    try hold.send()
                    try await queue.enqueue { }
                }
                let actualSaved = try await saved.execute()
                try await Container.healthWriteQueue().enqueue { }

                #expect(actualSaved.start == twoPM)
                #expect(!Container.unkeptMigraines().contains(actualSaved.id))
                verify(healthService).save(.matching { $0.start == twoPM }).called(.once)
            }
        }
    }
}
