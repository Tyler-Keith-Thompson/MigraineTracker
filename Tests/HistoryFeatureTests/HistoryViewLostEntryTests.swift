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

// A migraine added in History whose save fails where the screen can't say so, as the person left or has
// the log over it: RootView shows what `lostMigraines` holds. See HistoryViewAddMigraineTests.swift for how the screen is set up and left.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewLostEntryTests {
    @Test func aMigraineWhoseSaveFailsOnceTheScreenIsGoneIsLostRatherThanDropped() async throws {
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
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    // Held at a gate the test opens, so the screen goes away mid-save.
                    .append(.any).willProduce { _ in
                        DeferredTask {
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            throw MigraineLogError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let expectedStarts = [twoPM]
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
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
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

                #expect(lost.entries.map(\.entry.start) == expectedStarts)
                #expect(lost.entries.map(\.change) == [.save])
                #expect(lost.entries.map(\.standing) == [.failed])
                verify(healthService).save(.matching { $0.start == twoPM }).called(.never)
            }
        }
    }

    @Test func aPastMigraineWhoseSaveFailsOnceTheScreenIsGoneIsLostAtItsOwnStart() async throws {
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
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    // Held at a gate the test opens, so the screen goes away mid-save.
                    .append(.any).willProduce { _ in
                        DeferredTask {
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            throw MigraineLogError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                // 1:17 PM.
                let picked = Date(timeIntervalSince1970: 1_797_340_620)
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let expectedStarts = [picked]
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
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addPastMigraine").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker().select(date: picked)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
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

                #expect(lost.entries.map(\.entry.start) == expectedStarts)
                #expect(lost.entries.map(\.change) == [.save])
                #expect(lost.entries.map(\.standing) == [.failed])
                verify(healthService).save(.matching { $0.start == picked }).called(.never)
            }
        }
    }

    // "Your log", pushed while the save runs, covers the callout, so the app's card says it over the log.
    @Test func aMigraineWhoseSaveFailsUnderYourLogIsLostRatherThanSaidOutOfSight() async throws {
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
                let logged = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [logged] }.eraseToAnyUnitOfWork() }
                    // Held at a gate the test opens, so the log is over the screen by the save's end.
                    .append(.any).willProduce { _ in
                        DeferredTask {
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            throw MigraineLogError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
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
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let lost = Container.lostMigraines()
                let expectedStarts = [twoPM]
                var saysSoUnderneath = true
                var canAddAgain = false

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
                    try await saveStarted.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                    }
                    try releaseSave.send()
                    try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        saysSoUnderneath = (try? view.find(viewWithAccessibilityIdentifier: "addedMigraine")) != nil
                        canAddAgain = try !view.find(viewWithAccessibilityIdentifier: "addMigraine").button().isDisabled()
                    }
                }
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }

                #expect(lost.entries.map(\.entry.start) == expectedStarts)
                #expect(lost.entries.map(\.change) == [.save])
                #expect(lost.entries.map(\.standing) == [.failed])
                #expect(!saysSoUnderneath)
                #expect(canAddAgain)
                verify(healthService).save(.any).called(.never)
                // The card says it, once.
                verify(announcements).announce(.any).called(.never)
            }
        }
    }

    // The card saves it over History, which didn't log it, so nothing else tells History the log changed.
    @Test func aLostEntrySavedFromTheCardShowsInYourLog() async throws {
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
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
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
                let lostEntry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_343_200))
                let records = HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals())
                let lost = Container.lostMigraines()
                MigraineLogState.failed(lostEntry).abandon(
                    health: healthService, records: records, lost: lost, queue: Container.healthWriteQueue()
                )
                let label = "Delete the migraine of Tuesday, December 15, 2026 at 2:00\u{202F}PM"
                var listedBefore = true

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
                        listedBefore = (try? view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == label })) != nil
                    }
                    let work = lost.retry(
                        LostMigraine.Identifier(of: .save, to: lostEntry),
                        log: migraineLog, health: healthService, records: records, queue: Container.healthWriteQueue()
                    )
                    _ = await work?.value
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == label })
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }

                #expect(!listedBefore)
                #expect(lost.changeCount == 1)
            }
        }
    }
}
