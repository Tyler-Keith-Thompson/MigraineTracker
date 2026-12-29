import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import CalendarService
import Clocks
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
import LocalNotificationsModule
import LocationService
import MigraineLog
import MigraineLogging
import MigrainePrediction
import MigraineRiskService
import Mockable
import Onboarding
import OptionalFeatures
import PressureHistory
import PressureUnits
import SettingsFeature
import SummaryWriting
import SwiftUI
import Testing
import UsageAnalytics
import ViewInspector
import WeatherHistory
@testable import InsightsFeature
@testable import HistoryFeature
@testable import HomeFeature
@testable import RootFeature

// A feature turned on in Settings shows the next time its screen does, with no relaunch, and goes the
// same way. The person doesn't share how they use the app, and no flag client is registered, whose
// use would stop the test, so the pick on the device is all it takes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RootViewOptionalFeatureTests {
    @Test func aFeatureTurnedOnOrOffReachesHomeAndHistoryTheNextTimeTheyShow() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours).quietHours.willReturn(.standard)
                Container.quietHoursPreference.register { quietHours }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let onboardingRecord = MockOnboardingRecord()
                given(onboardingRecord).seenPages.willReturn(Set(OnboardingPage.allCases))
                Container.onboardingRecord.register { onboardingRecord }
                let featureSuite = "RootViewOptionalFeatureTests.\(UUID().uuidString)"
                let featureDefaults = try #require(UserDefaults(suiteName: featureSuite))
                defer { featureDefaults.removePersistentDomain(forName: featureSuite) }
                Container.optionalFeatureDefaults.register { featureDefaults }
                Container.optionalFeaturePreference.useProduction()
                let locationService = MockLocationService()
                Container.barometerService.register { barometerService }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                Container.migraineLogStore.useProduction()
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "RootViewTests.\(UUID().uuidString)"))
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
                given(mainKind).isPicked.willReturn(false)
                Container.mainPainKindPreference.register { mainKind }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService)
                    .access.willReturn(.notDetermined)
                    .load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
                Container.calendarService.register { calendarService }
                let calendarUse = MockCalendarUsePreference()
                given(calendarUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { _ in } }
                Container.calendarUsePreference.register { calendarUse }
                let healthUse = MockHealthUsePreference()
                given(healthUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { _ in } }
                Container.healthUsePreference.register { healthUse }
                let medicationUse = MockMedicationUsePreference()
                given(medicationUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { _ in } }
                Container.medicationUsePreference.register { medicationUse }
                let urlOpener = MockURLOpener()
                given(urlOpener).canOpen(.any).willReturn(true)
                Container.settingsClock.register { AnyClock(TestClock()) }
                Container.settingsURLOpener.register { urlOpener }
                let deviceSync = MockDeviceSync()
                given(deviceSync)
                    .status.willReturn(.syncing)
                    .isUntouched.willReturn(true)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.insightsModel.useProduction()
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                Container.insightsCalendar.register { Calendar(identifier: .gregorian) }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.announcementService.useProduction()
                let featurePreference = Container.optionalFeaturePreference()
                var actualFeatures: [Set<OptionalFeature>] = []
                var actualHomeFeatures: [Set<OptionalFeature>] = []

                let sut = RootView()
                try await ViewHosting.host(sut) {
                    _ = try await started.execute()
                    for isOn in [false, true, false] {
                        // As the switch in Settings does, which SettingsNewFeaturesTests pins: a child
                        // view's own state, its page included, can't be read through this one.
                        if isOn {
                            featurePreference.turnOn(.allWeatherChart)
                        } else {
                            featurePreference.turnOff(.allWeatherChart)
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(button: "History").tap()
                        }
                        // What they draw with them, HistoryViewAllWeatherTests and HomeViewAllWeatherTests pin.
                        try await sut.inspection.inspect { view in
                            actualFeatures.append(try view.find(HistoryView.self).actualView().optionalFeatures)
                            try view.find(button: "Home").tap()
                        }
                        try await sut.inspection.inspect { view in
                            actualHomeFeatures.append(try view.find(HomeView.self).actualView().optionalFeatures)
                        }
                    }
                }

                #expect(actualFeatures == [[], [.allWeatherChart], []])
                #expect(actualHomeFeatures == [[], [.allWeatherChart], []])
                verify(analytics).setGranted(.any).called(.never)
            }
        }
    }
}
