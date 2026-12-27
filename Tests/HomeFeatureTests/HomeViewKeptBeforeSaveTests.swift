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
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature

// An entry whose Undo time runs out just before another is saved in its place, by the read of the log
// before that save ending or by the screen going away: each is copied to Health once. Set up as
// HomeViewRepeatInLogTests, with a headache first and a migraine after, so nothing is asked. Health
// says the person wasn't asked as the screen loads, so loading it reads neither the clock nor the
// log, and that they were from then on. See HomeViewTests.swift for withMainSerialExecutor.
//
// The copy of a kept entry starts on SwiftUI's next update, and nothing a test can wait on comes
// between the end of Undo's time and that update. So the first two tests try a run of orders instead:
// each lets a number of turns of the main queue go by, from the start of the advance that ends Undo's
// time, before the event that saves the second entry. The clock ends Undo's sleep at the 31st turn, in
// the middle of the run, and both entries are copied in every order. The save falls between the end
// of Undo's time and the update at 30 turns when the read ends, and in no order tried when the screen
// leaves, which saves through the same `HomeView.save`.
// 2026-12-15T15:42Z is 1_797_349_320.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewKeptBeforeSaveTests {
    @Test(arguments: 24..<36)
    func anEntryWhoseUndoEndsWhileTheLogIsReadIsCopiedOnceWhenTheReadEnds(_ turns: Int) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let logged = LockIsolated<[MigraineEntry]>([])
                let copied = LockIsolated<[MigraineEntry]>([])
                let (parked, park) = AsyncStream.makeStream(of: CheckedContinuation<Void, Never>.self)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .entries(in: .any).willProduce { _ in DeferredTask { () -> [MigraineEntry] in
                            await withCheckedContinuation { park.yield($0) }
                            return []
                        }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask { copied.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKeptBeforeSaveTests.\(UUID().uuidString)"))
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
                let expectedStarts = [first, second]

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    var parkedIterator = parked.makeAsyncIterator()
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Log another kind of pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await homeClock.checkSuspension()) == nil, timeout: .seconds(5))
                    // The read has half a second left once Undo's time ends.
                    await homeClock.advance(by: .milliseconds(9_500))
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    let read = try #require(await parkedIterator.next())
                    let undoEnds = homeClock.now.advanced(by: .milliseconds(500))
                    let advance = Task { await homeClock.advance(to: undoEnds) }
                    for _ in 0..<turns { await Task.yield() }
                    read.resume()
                    await advance.value
                    try await wait(until: logged.value.count == 2, timeout: .seconds(5))
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await homeClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await homeClock.advance(by: MigraineLogState.undoTime)
                    try await wait(until: copied.value.contains { $0.start == second }, timeout: .seconds(5))
                }
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }
                let actualUnkept = logged.value.filter { Container.unkeptMigraines().contains($0.id) }

                #expect(logged.value.map(\.start) == expectedStarts)
                #expect(copied.value.map(\.start) == expectedStarts)
                #expect(actualUnkept.isEmpty)
                verify(healthService).requestAuthorization().called(.never)
            }
        }
    }

    @Test(arguments: 24..<36)
    func anEntryWhoseUndoEndsWhileTheLogIsReadIsCopiedOnceWhenTheScreenLeaves(_ turns: Int) async throws {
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
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let logged = LockIsolated<[MigraineEntry]>([])
                let copied = LockIsolated<[MigraineEntry]>([])
                let (parked, park) = AsyncStream.makeStream(of: CheckedContinuation<Void, Never>.self)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .entries(in: .any).willProduce { _ in DeferredTask { () -> [MigraineEntry] in
                            await withCheckedContinuation { park.yield($0) }
                            return []
                        }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask { copied.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKeptBeforeSaveTests.\(UUID().uuidString)"))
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
                let expectedStarts = [first, second]
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let presence = Presence()

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, presence: presence) { disappeared.yield() }
                try await ViewHosting.host(host) {
                    var parkedIterator = parked.makeAsyncIterator()
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Log another kind of pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await homeClock.checkSuspension()) == nil, timeout: .seconds(5))
                    // The read has half a second left once Undo's time ends.
                    await homeClock.advance(by: .milliseconds(9_500))
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    let read = try #require(await parkedIterator.next())
                    let undoEnds = homeClock.now.advanced(by: .milliseconds(500))
                    let advance = Task { await homeClock.advance(to: undoEnds) }
                    for _ in 0..<turns { await Task.yield() }
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    await advance.value
                    read.resume()
                    // No Undo was offered for the second, so it is copied once its save lands.
                    try await wait(until: copied.value.contains { $0.start == second }, timeout: .seconds(5))
                }
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }
                let actualUnkept = logged.value.filter { Container.unkeptMigraines().contains($0.id) }

                #expect(logged.value.map(\.start) == expectedStarts)
                #expect(copied.value.map(\.start) == expectedStarts)
                #expect(actualUnkept.isEmpty)
                verify(healthService).requestAuthorization().called(.never)
            }
        }
    }

    // The words of a kept entry stay on screen, and so does its state, after its copy is done.
    @Test func anEntryCopiedLongAgoIsNotCopiedAgainByALaterSave() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let logged = LockIsolated<[MigraineEntry]>([])
                let copied = LockIsolated<[MigraineEntry]>([])
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask { copied.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKeptBeforeSaveTests.\(UUID().uuidString)"))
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
                let expectedStarts = [first, second]

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Log another kind of pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await homeClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await homeClock.advance(by: MigraineLogState.undoTime)
                    try await wait(until: copied.value.count == 1, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(until: logged.value.count == 2, timeout: .seconds(5))
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await homeClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await homeClock.advance(by: MigraineLogState.undoTime)
                    try await wait(until: copied.value.contains { $0.start == second }, timeout: .seconds(5))
                }
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }
                let actualUnkept = logged.value.filter { Container.unkeptMigraines().contains($0.id) }

                #expect(logged.value.map(\.start) == expectedStarts)
                #expect(copied.value.map(\.start) == expectedStarts)
                #expect(actualUnkept.isEmpty)
                verify(healthService).requestAuthorization().called(.never)
            }
        }
    }
}
