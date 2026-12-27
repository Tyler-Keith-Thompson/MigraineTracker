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
import Events
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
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
import SwiftUITracking
import Synchronization
import Testing
import UsageAnalytics
import ViewInspector
import WeatherHistory
@testable import InsightsFeature
@testable import RootFeature

// The app's own analytics client, opted in, over mocked destinations, with its tracker set around
// RootView as the app sets it, in a window of the app's scene, so what reaches PostHog's seam is
// what the person's taps on the bar send. withMainSerialExecutor swaps a process-wide hook, which races when several test targets
// share a process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays. The client delivers on a task of its own, so the test reads what the
// destinations received only once finish() has delivered everything.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RootViewScreenTrackingTests {
    @Test func eachTabTheBarShowsReachesBothDestinationsAsOneScreenViewInOrder() async throws {
        let suiteName = "RootViewScreenTrackingTests.\(UUID().uuidString)"
        let analyticsDefaults = try #require(UserDefaults(suiteName: suiteName))
        analyticsDefaults.removePersistentDomain(forName: suiteName)
        defer { analyticsDefaults.removePersistentDomain(forName: suiteName) }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let expected = ["Home", "History", "Insights", "Settings", "Home"]
                let onDevice = Mutex<[String]>([])
                let server = Mutex<[String]>([])
                // Sent once a destination holds as many screen views as the test taps through. The
                // client hands each record on alone, so the last tab's view reaching both
                // destinations says it was tracked, which a view of the tree alone can't.
                let onDeviceHoldsEveryScreen = SingleValueSubject<Void>()
                let serverHoldsEveryScreen = SingleValueSubject<Void>()
                let deviceDestination = MockAnalyticsDestination()
                given(deviceDestination).receive(.any).willProduce { batch in
                    let count = onDevice.withLock { screens in
                        screens += batch.compactMap { ($0.event as? ScreenViewed)?.screen }
                        return screens.count
                    }
                    if count == expected.count {
                        try? onDeviceHoldsEveryScreen.send()
                    }
                    return DeferredTask {}
                }
                let serverDestination = MockAnalyticsDestination()
                given(serverDestination).receive(.any).willProduce { batch in
                    let count = server.withLock { screens in
                        screens += batch.compactMap { ($0.event as? ScreenViewed)?.screen }
                        return screens.count
                    }
                    if count == expected.count {
                        try? serverHoldsEveryScreen.send()
                    }
                    return DeferredTask {}
                }
                analyticsDefaults.set(true, forKey: "usageAnalyticsGranted")
                Container.analyticsDefaults.register { analyticsDefaults }
                Container.analyticsDestination.register { deviceDestination }
                Container.analyticsServerDestination.register { serverDestination }
                Container.analyticsRecordStore.register { nil }
                Container.analyticsClient.useProduction()
                let analytics = Container.analyticsClient()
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
                Container.optionalFeatureDefaults.useProduction()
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

                let sut = RootView()
                // A window of the test host's scene, as the app's own window is: a window made
                // without one (ViewHosting's) never lays out a screen the bar swaps in, so
                // trackScreen(_:) never tracks it there.
                let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
                let window = UIWindow(windowScene: scene)
                window.rootViewController = UIHostingController(rootView: sut.tracker(analytics.tracker))
                window.isHidden = false
                defer { window.isHidden = true }
                _ = try await started.execute()
                try await sut.inspection.inspect { view in
                    try view.find(button: "History").tap()
                }
                try await sut.inspection.inspect { view in
                    try view.find(button: "Insights").tap()
                }
                // The insights' refresh outlives the screen, so it is let end here, in this
                // test's container, before the screen goes.
                try await wait(
                    until: await MainActor.run { Container.insightsModel().state != .loading },
                    timeout: .seconds(5)
                )
                try await sut.inspection.inspect { view in
                    try view.find(button: "Settings").tap()
                }
                try await sut.inspection.inspect { view in
                    try view.find(button: "Home").tap()
                }
                // trackScreen(_:) tracks Home once the view behind it joins the window, which can
                // come in a layout pass after the update the inspection waits for, and finish()
                // drops whatever is tracked after it, so the test waits for that view itself.
                _ = try await onDeviceHoldsEveryScreen.execute()
                _ = try await serverHoldsEveryScreen.execute()
                await analytics.finish()

                let actualOnDevice = onDevice.withLock { $0 }
                let actualServer = server.withLock { $0 }
                #expect(actualOnDevice == expected)
                #expect(actualServer == expected)
            }
        }
    }
}
