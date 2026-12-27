import Afluent
import AfluentTesting
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import DesignSystem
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

// What VoiceOver says once starting a new history has ended (MT-156): the panel's title and the line
// under it, the first time a failure and then, tried again, a success, and nothing for the offer the
// check brings or the question a tap opens. The announcement is made in the same turn of the main actor
// as the words, so the test waits for the words alone. See HomeViewStartOverTests.swift for how the
// check is steered, and HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewStartOverAnnouncementTests {
    @Test(arguments: ["iPhone", "iPad"])
    func startingANewHistoryAnnouncesItsFailureAndItsSuccessInThePanelsWords(deviceName: String) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask { throw PressureHistoryError.cannotSave }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce { DeferredTask { KeySharingOutcome.localOnly }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverAnnouncementTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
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
                let expectedFailure = ["The new history didn't start", "Unlock your \(deviceName) and try again."]
                let expectedStart = ["A new history has started", "New readings and the pain you log are saved from now on."]

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.deviceName, deviceName)) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start a new history").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start over") }) != nil,
                        timeout: .seconds(5)
                    )
                    // The check found the offer with no tap, and the question is what the tap opened.
                    verify(announcements).announce(.any).called(.never)
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start over").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            for words in expectedFailure { _ = try view.find(text: words) }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    verify(announcements)
                        .announce(.value(expectedFailure.joined(separator: ". "))).called(.once)
                        .announce(.any).called(.once)
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Try again").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            for words in expectedStart { _ = try view.find(text: words) }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(announcements)
                    .announce(.value(expectedStart.joined(separator: ". "))).called(.once)
                    .announce(.any).called(.exactly(2))
            }
        }
    }
}
