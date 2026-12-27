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

// The offer to start a new history on an iPad: the test hosts the home screen with the environment's
// device name the app's root sets there, and goes through the offer, the question and a removal
// that fails, reading the words that name the device at each. HomeViewStartOverTests pins the
// iPhone's words and how the offer works; see it for how the barometer's reading starts the check.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewStartOverDeviceNameTests {
    @Test func onAnIPadTheOfferTheQuestionAndTheFailureNameTheIPad() async throws {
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
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverDeviceNameTests.\(UUID().uuidString)"))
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
                Container.announcementService.useProduction()
                let expectedOfferTitle = "Your earlier history can't be opened on this iPad"
                let expectedOfferDetails = [
                    "This iPad no longer has the key to your pressure readings and pain log.",
                    "Your earlier history will be removed from this iPad and can't be brought back here."
                ]
                let expectedQuestionDetail = "Your earlier readings and pain log will be removed from this iPad. You can't undo this."
                let expectedStartOverHint = "Removes the earlier history from this iPad."
                let expectedFailureDetail = "Unlock your iPad and try again."
                var actualStartOverHint: String?
                var failureShown = false

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US")).environment(\.deviceName, "iPad")) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedOfferTitle)
                        for detail in expectedOfferDetails {
                            _ = try view.find(text: detail)
                        }
                        try view.find(button: "Start a new history").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start over") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedQuestionDetail)
                        actualStartOverHint = try view.find(button: "Start over").accessibilityHint().string()
                        try view.find(button: "Start over").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Try again") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        failureShown = (try? view.find(text: expectedFailureDetail)) != nil
                    }
                }

                #expect(actualStartOverHint == expectedStartOverHint)
                #expect(failureShown)
            }
        }
    }
}
