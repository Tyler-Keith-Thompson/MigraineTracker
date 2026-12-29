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

// A deletion in History's log, or the Undo of a migraine added there, whose removal fails where the screen
// can't say so, as the person left or has the log over it: RootView shows what `lostMigraines` holds.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewLostRemovalTests {
    // The screen is hosted in a view that takes it away while the removal waits at its gate, as the bar does.
    @Test func aDeletionThatFailsOnceTheScreenIsGoneIsLostRatherThanDropped() async throws {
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
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let asked = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [entry] }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { _ in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            throw MigraineLogError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let presence = Presence()

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, presence: presence) { disappeared.yield() }
                try await ViewHosting.host(host) {
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(button: "Delete")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Delete").tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await asked.execute()
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    try release.send()
                }
                let lost = Container.lostMigraines()
                try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                try await Container.healthWriteQueue().enqueue { }
                let expected = [entry]

                #expect(lost.entries.map(\.entry) == expected)
                #expect(lost.entries.map(\.change) == [.removal])
                #expect(lost.entries.map(\.standing) == [.failed])
                verify(migraineLog).remove(.value(entry)).called(.once)
                verify(healthService).delete(.any).called(.never)
                // The card says it, once.
                verify(announcements).announce(.any).called(.never)
            }
        }
    }

    // A view that keeps its screens brings this one back as it was left. Said there too, or deleted again
    // there, the failure would be told twice.
    @Test func aDeletionStillRunningWhenHistoryIsShownAgainIsToldOnceByTheCardWhenItFails() async throws {
        final class Selection: ObservableObject {
            @Published var tab = 0
        }
        struct Host: View {
            let screen: HistoryView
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
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let asked = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let (appearances, appeared) = AsyncStream.makeStream(of: Void.self)
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [entry] }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { _ in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            throw MigraineLogError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let selection = Selection()
                let lost = Container.lostMigraines()
                var saidInTheLog = true

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, selection: selection, onAppear: { appeared.yield() }, onDisappear: { disappeared.yield() })
                try await ViewHosting.host(host) {
                    var appearancesIterator = appearances.makeAsyncIterator()
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    try #require(await appearancesIterator.next())
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(button: "Delete")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Delete").tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await asked.execute()
                    selection.tab = 1
                    try #require(await disappearancesIterator.next())
                    selection.tab = 0
                    try #require(await appearancesIterator.next())
                    try await sut.inspection.inspect { _ in }
                    try release.send()
                    try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        saidInTheLog = (try? view.find(ViewType.Text.self, where: { try $0.string().contains("wasn't deleted") })) != nil
                    }
                }
                try await Container.healthWriteQueue().enqueue { }
                let expected = [entry]

                #expect(lost.entries.map(\.entry) == expected)
                #expect(lost.entries.map(\.change) == [.removal])
                #expect(lost.entries.map(\.standing) == [.failed])
                #expect(!saidInTheLog)
                // Coming back starts no second removal.
                verify(migraineLog).remove(.value(entry)).called(.once)
                verify(healthService).delete(.any).called(.never)
                // The card says it, once.
                verify(announcements).announce(.any).called(.never)
            }
        }
    }

    @Test func anUndoThatFailsOnceTheScreenIsGoneIsLostRatherThanDropped() async throws {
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
                let removalStarted = SingleValueSubject<Void>()
                let releaseRemoval = SingleValueSubject<Void>()
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    // Held at a gate the test opens, so the screen goes away mid-removal.
                    .remove(.any).willProduce { _ in
                        DeferredTask {
                            try? removalStarted.send()
                            try await releaseRemoval.execute()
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
                            try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine").button().tap()
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await removalStarted.execute()
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    try releaseRemoval.send()
                }
                let lost = Container.lostMigraines()
                try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }

                #expect(lost.entries.map(\.entry.start) == expectedStarts)
                #expect(lost.entries.map(\.change) == [.removal])
                #expect(lost.entries.map(\.standing) == [.failed])
                // Still in the log, so Health has it too.
                verify(healthService).save(.matching { $0.start == twoPM }).called(.once)
            }
        }
    }

    // "Your log", pushed while the removal runs, covers the callout, so the app's card says it over the log.
    @Test func anUndoThatFailsUnderYourLogIsLostRatherThanSaidOutOfSight() async throws {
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
                let removalStarted = SingleValueSubject<Void>()
                let releaseRemoval = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [logged] }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    // Held at a gate the test opens, so the log is over the screen by the removal's end.
                    .remove(.any).willProduce { _ in
                        DeferredTask {
                            try? removalStarted.send()
                            try await releaseRemoval.execute()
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
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine").button().tap()
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await removalStarted.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                    }
                    try releaseRemoval.send()
                    try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        saysSoUnderneath = (try? view.find(viewWithAccessibilityIdentifier: "addedMigraine")) != nil
                        canAddAgain = try !view.find(viewWithAccessibilityIdentifier: "addMigraine").button().isDisabled()
                    }
                }
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }

                #expect(lost.entries.map(\.entry.start) == expectedStarts)
                #expect(lost.entries.map(\.change) == [.removal])
                #expect(lost.entries.map(\.standing) == [.failed])
                #expect(!saysSoUnderneath)
                #expect(canAddAgain)
                verify(healthService).save(.any).called(.never)
                // That it was added; the card says the rest.
                verify(announcements).announce(.any).called(.once)
            }
        }
    }

    // The log's own words take over, whichever way the deletion ends, so nothing is told twice or left to
    // try again for an entry that is gone.
    @Test(arguments: [nil, MigraineLogError.cannotSave])
    func deletingInTheLogAnEntryTheCardHoldsPutsItsCardAway(error: MigraineLogError?) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [entry] }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { _ in DeferredTask { if let error { throw error } }.eraseToAnyUnitOfWork() }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.announcementService.useProduction()
                let lost = Container.lostMigraines()
                // As an Undo that failed once its screen was gone.
                MigraineLogState.notRemoved(entry).abandon(
                    health: healthService,
                    records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                    lost: lost,
                    queue: Container.healthWriteQueue()
                )
                let identifier = error == nil ? "entryDeleted" : "entryDeleteFailure"

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(button: "Delete")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Delete").tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: identifier)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }

                #expect(lost.entries.isEmpty)
                verify(migraineLog).remove(.value(entry)).called(.once)
            }
        }
    }

    // The card removes it over History, which didn't, so nothing else tells History the log changed.
    @Test func anEntryRemovedFromTheCardLeavesYourLog() async throws {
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
                let lostEntry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_343_200))
                let logged = Mutex([lostEntry, MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0.removeAll { $0.id == entry.id } } }.eraseToAnyUnitOfWork()
                    }
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let records = HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals())
                let lost = Container.lostMigraines()
                MigraineLogState.notRemoved(lostEntry).abandon(
                    health: healthService, records: records, lost: lost, queue: Container.healthWriteQueue()
                )
                let label = "Delete the migraine of Tuesday, December 15, 2026 at 2:00\u{202F}PM"
                var listedBefore = false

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
                        LostMigraine.Identifier(of: .removal, to: lostEntry),
                        log: migraineLog, health: healthService, records: records, queue: Container.healthWriteQueue()
                    )
                    _ = await work?.value
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let isListed = (try? view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == label })) != nil
                            // Asked again until it goes, so a row still there is no failure of the test's.
                            if isListed { throw MigraineLogError.entryNotFound }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }

                #expect(listedBefore)
                #expect(lost.changeCount == 1)
            }
        }
    }

    // The log finds an entry by the hour it started in: the start it had would find nothing, and the card
    // would say an entry still in the log was removed.
    @Test func anEntryWhoseTimeIsChangedInTheLogIsStillRemovedFromTheCard() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogStore.useProduction()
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
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                // Six hours of weather, so the chart draws and marks the entries.
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: 1_797_349_920).addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(entry).execute()
                // As an Undo that failed once its screen was gone.
                let lost = Container.lostMigraines()
                let records = HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals())
                MigraineLogState.notRemoved(entry).abandon(
                    health: healthService, records: records, lost: lost, queue: Container.healthWriteQueue()
                )
                let changeLabel = "Change when the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM started"
                let moved = Date(timeIntervalSince1970: 1_797_336_000)
                let movedLabel = "Change when the migraine of Tuesday, December 15, 2026 at 12:00\u{202F}PM started"
                let expectedStarts = [moved]

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: changeLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: changeLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker().select(date: moved)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityLabel: movedLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let actualStarts = lost.entries.map(\.entry.start)
                _ = await lost.retry(
                    LostMigraine.Identifier(of: .removal, to: entry),
                    log: Container.migraineLogStore(), health: healthService, records: records, queue: Container.healthWriteQueue()
                )?.value
                let actualEntries = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(actualStarts == expectedStarts)
                #expect(actualEntries.isEmpty)
            }
        }
    }
}
