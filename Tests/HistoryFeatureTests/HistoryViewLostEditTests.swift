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

// A change of an entry's start, kind or triggers in History that ends where the screen can't say so, as the
// person left: RootView shows what `lostMigraines` holds. See HistoryViewLostRemovalTests.swift for a removal's.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewLostEditTests {
    /// What the person asks for in the log before they leave.
    enum Request: String, CaseIterable, CustomTestStringConvertible {
        case time
        case kind
        case triggers
        case deletion

        var testDescription: String { rawValue }

        /// The change of an entry, or nil for its deletion.
        var edit: EntryEdit? {
            switch self {
            case .time: .start(Date(timeIntervalSince1970: 1_797_336_000))
            case .kind: .kind(.backPain)
            case .triggers: .triggers(Triggers([.stress]))
            case .deletion: nil
            }
        }
    }

    // The screen is hosted in a view that takes it away while the change waits at its gate, as the bar does.
    @Test(arguments: [Request.time, .kind, .triggers])
    func aChangeThatFailsOnceTheScreenIsGoneIsLostWithWhatWasAskedFor(request: Request) async throws {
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
                let logged = Mutex([entry])
                // Each change waits at a gate the test opens, so the screen goes away while it runs.
                let asked = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .updateStart(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            throw MigraineLogError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                    .updateKind(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            throw MigraineLogError.cannotSave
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
                let edit = try #require(request.edit)
                let presence = Presence()
                let expected = [entry]

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, presence: presence) { disappeared.yield() }
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(host) {
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    let dayAndTime = "migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: "Change when the \(dayAndTime) started")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    switch request {
                    case .time:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Change when the \(dayAndTime) started").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker()
                                .select(date: Date(timeIntervalSince1970: 1_797_336_000))
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                        }
                    case .kind:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Change what kind of pain the \(dayAndTime) was").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(EntryKindSheet.self).find(button: "Back pain").tap()
                        }
                    case .triggers:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Add what came before the \(dayAndTime)").button().tap()
                        }
                        // The toggles open once the log's copy of the entry is read.
                        try await wait(
                            until: (try? await inspection.inspect { view in try view.find(button: "Stress").tap() }) != nil,
                            timeout: .seconds(5)
                        )
                    case .deletion:
                        Issue.record("A deletion that fails is HistoryViewLostRemovalTests' to pin")
                        return
                    }
                    try await asked.execute()
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    try release.send()
                }
                let lost = Container.lostMigraines()
                try await wait(until: !lost.entries.isEmpty, timeout: .seconds(5))
                try await Container.healthWriteQueue().enqueue { }

                #expect(lost.entries.map(\.entry) == expected)
                #expect(lost.entries.map(\.change) == [.edit(edit)])
                #expect(lost.entries.map(\.standing) == [.failed])
                #expect(lost.changeCount == 0)
                verify(healthService).delete(.any).called(.never)
                // The card says it, once.
                verify(announcements).announce(.any).called(.never)
            }
        }
    }

    // The bar makes the screen again each time, and the new one can read the log before the change ends.
    @Test(arguments: Request.allCases)
    func historyShownAgainBeforeAChangeEndsShowsTheLogAsItIsOnceItDoesAndNothingIsReported(request: Request) async throws {
        final class Selection: ObservableObject {
            @Published var showsSecond = false
        }
        struct Host: View {
            let first: HistoryView
            let second: HistoryView
            @ObservedObject var selection: Selection
            let onDisappear: () -> Void

            var body: some View {
                if selection.showsSecond {
                    second
                } else {
                    first.onDisappear(perform: onDisappear)
                }
            }
        }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let logged = Mutex([entry])
                // Each change waits at a gate the test opens, so the screen goes away while it runs.
                let asked = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .updateStart(of: .any, to: .any).willProduce { changed, start in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            logged.withLock { $0 = $0.map { $0.id == changed.id ? $0.replacingStart(with: start) : $0 } }
                        }.eraseToAnyUnitOfWork()
                    }
                    .updateKind(of: .any, to: .any).willProduce { changed, kind in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            logged.withLock { $0 = $0.map { $0.id == changed.id ? $0.replacingKind(with: kind) : $0 } }
                        }.eraseToAnyUnitOfWork()
                    }
                    .updateTriggers(of: .any, to: .any).willProduce { changed, triggers in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            logged.withLock { $0 = $0.map { $0.id == changed.id ? $0.replacingTriggers(with: triggers) : $0 } }
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { removed in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            logged.withLock { $0.removeAll { $0.id == removed.id } }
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

                let sut = HistoryView()
                let returned = HistoryView()
                // The polls below run off the main actor, so they hold the inspections rather than the views.
                let inspection = sut.inspection
                let returnedInspection = returned.inspection
                let host = Host(first: sut, second: returned, selection: selection) { disappeared.yield() }
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(host) {
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    let dayAndTime = "migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: "Change when the \(dayAndTime) started")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    switch request {
                    case .time:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Change when the \(dayAndTime) started").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker()
                                .select(date: Date(timeIntervalSince1970: 1_797_336_000))
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                        }
                    case .kind:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Change what kind of pain the \(dayAndTime) was").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(EntryKindSheet.self).find(button: "Back pain").tap()
                        }
                    case .triggers:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Add what came before the \(dayAndTime)").button().tap()
                        }
                        // The toggles open once the log's copy of the entry is read.
                        try await wait(
                            until: (try? await inspection.inspect { view in try view.find(button: "Stress").tap() }) != nil,
                            timeout: .seconds(5)
                        )
                    case .deletion:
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
                    }
                    try await asked.execute()
                    selection.showsSecond = true
                    try #require(await disappearancesIterator.next())
                    // The new screen has read the log as it was before the change ends.
                    try await wait(
                        until: (try? await returnedInspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: "Change when the \(dayAndTime) started")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try release.send()
                    try await wait(
                        until: (try? await returnedInspection.inspect { view in
                            switch request {
                            case .time:
                                let moved = "Change when the migraine of Tuesday, December 15, 2026 at 12:00\u{202F}PM started"
                                _ = try view.find(viewWithAccessibilityLabel: moved)
                            case .kind:
                                let changed = "Change when the back pain of Tuesday, December 15, 2026 at 3:42\u{202F}PM started"
                                _ = try view.find(viewWithAccessibilityLabel: changed)
                            case .triggers:
                                _ = try view.find(text: "Before it: stress")
                            case .deletion:
                                // Asked again until the row goes, so one still there is no failure of the test's.
                                if (try? view.find(button: "Delete")) != nil { throw MigraineLogError.entryNotFound }
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }

                #expect(lost.entries.isEmpty)
                #expect(lost.changeCount == 1)
                verify(announcements).announce(.any).called(.never)
            }
        }
    }

    // A view that keeps its screens brings this one back as it was left. Said there too, or made again
    // there, the failure would be told twice.
    @Test(arguments: [Request.time, .kind])
    func aChangeStillRunningWhenHistoryIsShownAgainIsToldOnceByTheCardWhenItFails(request: Request) async throws {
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
                let logged = Mutex([entry])
                // Each change waits at a gate the test opens, so the screen goes away while it runs.
                let asked = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let (appearances, appeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .updateStart(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            throw MigraineLogError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                    .updateKind(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask {
                            try? asked.send()
                            try await release.execute()
                            throw MigraineLogError.cannotSave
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
                let edit = try #require(request.edit)
                var saidInTheLog = true
                var showsSheet = true

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, selection: selection, onAppear: { appeared.yield() }, onDisappear: { disappeared.yield() })
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(host) {
                    var appearancesIterator = appearances.makeAsyncIterator()
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    try #require(await appearancesIterator.next())
                    let dayAndTime = "migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: "Change when the \(dayAndTime) started")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    switch request {
                    case .time:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Change when the \(dayAndTime) started").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker()
                                .select(date: Date(timeIntervalSince1970: 1_797_336_000))
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                        }
                    case .kind:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Change what kind of pain the \(dayAndTime) was").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(EntryKindSheet.self).find(button: "Back pain").tap()
                        }
                    case .triggers:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Add what came before the \(dayAndTime)").button().tap()
                        }
                        // The toggles open once the log's copy of the entry is read.
                        try await wait(
                            until: (try? await inspection.inspect { view in try view.find(button: "Stress").tap() }) != nil,
                            timeout: .seconds(5)
                        )
                    case .deletion:
                        Issue.record("A deletion that fails is HistoryViewLostRemovalTests' to pin")
                        return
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
                        saidInTheLog = (try? view.find(viewWithAccessibilityIdentifier: "entryChangeFailure")) != nil
                        showsSheet = (try? view.find(MigraineStartSheet.self)) != nil || (try? view.find(EntryKindSheet.self)) != nil
                    }
                }

                #expect(lost.entries.map(\.change) == [.edit(edit)])
                #expect(lost.entries.map(\.standing) == [.failed])
                #expect(!saidInTheLog)
                #expect(!showsSheet)
                // Coming back starts no second change.
                verify(migraineLog)
                    .updateStart(of: .any, to: .any).called(request == .time ? .once : .never)
                    .updateKind(of: .any, to: .any).called(request == .kind ? .once : .never)
                verify(announcements).announce(.any).called(.never)
            }
        }
    }

    // The log says what becomes of it now, whichever way it ends, and trying the older one again would undo it.
    @Test(arguments: [Request.time, .kind, .triggers], [nil, MigraineLogError.cannotSave])
    func aChangeMadeInTheLogPutsAwayTheCardOfAnEarlierOneThatFailed(request: Request, error: MigraineLogError?) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let asked = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [entry] }.eraseToAnyUnitOfWork() }
                    .updateStart(of: .any, to: .any).willProduce { _, _ in DeferredTask { if let error { throw error } }.eraseToAnyUnitOfWork() }
                    .updateKind(of: .any, to: .any).willProduce { _, _ in DeferredTask { if let error { throw error } }.eraseToAnyUnitOfWork() }
                    .updateTriggers(of: .any, to: .any).willProduce { _, _ in DeferredTask { if let error { throw error } }.eraseToAnyUnitOfWork() }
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
                given(announcements).announce(.any).willProduce { _ in try? asked.send() }
                Container.announcementService.register { announcements }
                let lost = Container.lostMigraines()
                let earlier: EntryEdit = switch request {
                case .time: .start(Date(timeIntervalSince1970: 1_797_330_000))
                case .kind: .kind(.headache)
                case .triggers, .deletion: .triggers(Triggers([.alcohol]))
                }
                lost.abandon(earlier, to: entry, isMade: false)

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(host) {
                    let dayAndTime = "migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: "Change when the \(dayAndTime) started")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    switch request {
                    case .time:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Change when the \(dayAndTime) started").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker()
                                .select(date: Date(timeIntervalSince1970: 1_797_336_000))
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                        }
                    case .kind:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Change what kind of pain the \(dayAndTime) was").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(EntryKindSheet.self).find(button: "Back pain").tap()
                        }
                    case .triggers:
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityLabel: "Add what came before the \(dayAndTime)").button().tap()
                        }
                        // The toggles open once the log's copy of the entry is read.
                        try await wait(
                            until: (try? await inspection.inspect { view in try view.find(button: "Stress").tap() }) != nil,
                            timeout: .seconds(5)
                        )
                    case .deletion:
                        Issue.record("A deletion that fails is HistoryViewLostRemovalTests' to pin")
                        return
                    }
                    // The screen says what became of it.
                    try await asked.execute()
                }

                #expect(lost.entries.isEmpty)
                #expect(lost.changeCount == 0)
                verify(announcements).announce(.any).called(.once)
            }
        }
    }
}
