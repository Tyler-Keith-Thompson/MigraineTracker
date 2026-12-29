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
import PressureUnits
import SwiftUI
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// A deletion copied into Apple Health. The log is the real one, kept in memory, or a mock where a
// removal must fail; the Health service is a mock whose removal opens a gate the test waits on, as
// the screen never waits for it. See HistoryViewTests.swift for withMainSerialExecutor and the
// inspection polls.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewHealthTests {
    @Test func deletingAMigraineRemovesItFromHealthToo() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogStore.useProduction()
                let removed = SingleValueSubject<MigraineEntry>()
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).delete(.any).willProduce { entry in
                    DeferredTask { try? removed.send(entry) }.eraseToAnyUnitOfWork()
                }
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
                try await Container.migraineLogStore().append(entry).execute()
                let emptyLog = "No migraines logged yet. Tap \"I have a migraine\" on Home when one starts."
                let expected = entry
                var actual: MigraineEntry?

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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: emptyLog) }) != nil,
                        timeout: .seconds(5)
                    )
                    actual = try await removed.execute()
                }

                #expect(actual == expected)
            }
        }
    }

    // Every write to Health runs on one queue, in the order asked for, so a deletion can't land
    // before a save of the same migraine still on its way: the home screen's save is played here by
    // a job on that queue, held at a gate the test opens.
    @Test func aDeletionWaitsForAWriteToHealthAskedForBeforeIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogStore.useProduction()
                let calls = Mutex<[String]>([])
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let removed = SingleValueSubject<Void>()
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService)
                    .save(.any).willProduce { _ in
                        DeferredTask {
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            calls.withLock { $0.append("save") }
                        }
                        .eraseToAnyUnitOfWork()
                    }
                    .delete(.any).willProduce { _ in
                        DeferredTask {
                            calls.withLock { $0.append("delete") }
                            try? removed.send()
                        }
                        .eraseToAnyUnitOfWork()
                    }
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
                try await Container.migraineLogStore().append(entry).execute()
                let queue = Container.healthWriteQueue()
                queue.enqueueWithoutWaiting {
                    try await healthService.save(entry).execute()
                }
                try await saveStarted.execute()
                let emptyLog = "No migraines logged yet. Tap \"I have a migraine\" on Home when one starts."
                let expected = ["save", "delete"]
                var actualBeforeRelease: [String]?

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
                    // The list is read again once the log's removal is done, which is when the
                    // deletion was put on the queue.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: emptyLog) }) != nil,
                        timeout: .seconds(5)
                    )
                    actualBeforeRelease = calls.withLock { $0 }
                    try releaseSave.send()
                    try await removed.execute()
                }
                let actual = calls.withLock { $0 }

                #expect(actualBeforeRelease?.isEmpty == true)
                #expect(actual == expected)
            }
        }
    }

    @Test(arguments: [HealthServiceError.notAuthorized, .unavailable, .cannotDelete])
    func aRemovalHealthRefusesStillDeletesTheMigraineFromTheList(_ failure: HealthServiceError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogStore.useProduction()
                let attempted = SingleValueSubject<Void>()
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).delete(.any).willProduce { _ in
                    DeferredTask {
                        try? attempted.send()
                        throw failure
                    }
                    .eraseToAnyUnitOfWork()
                }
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
                try await Container.migraineLogStore().append(entry).execute()
                let expected = "No migraines logged yet. Tap \"I have a migraine\" on Home when one starts."
                let expectedEntries: [MigraineEntry] = []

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
                    try await attempted.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let actualEntries = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actualEntries == expectedEntries)
            }
        }
    }

    @Test func aDeletionTheLogRefusesLeavesHealthAlone() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [entry] }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let expected = "That migraine wasn't deleted. Try again."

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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(healthService).delete(.any).called(.never)
            }
        }
    }
}
