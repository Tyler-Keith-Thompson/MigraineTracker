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
@testable import AllWeatherChart
@testable import InsightsFeature
@testable import HistoryFeature
@testable import HomeFeature
@testable import RootFeature

extension HistoryFeature::Inspection: InspectionEmissary { }

// The series picked in the key of Home's chart of all the weather, over a trip to History, which has picks
// of its own. Hourly weather from 9:52 AM to 3:52 PM on December 15, 2026, UTC, with nothing forecast.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RootViewWeatherPicksTests {
    @Test func homesPicksOutliveATripToHistoryAndEachScreensPicksAreItsOwn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (0 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: BarometerService::Coordinate(latitude: 39.74, longitude: -104.99),
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour), unit: .fahrenheit), relativeHumidity: 50 + Double(hour)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { WeatherForecast(readings: []) }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                }
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours).quietHours.willReturn(.standard)
                Container.quietHoursPreference.register { quietHours }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).readings().willReturn(PressureReadings { $0.finish(throwing: .unavailable) })
                let onboardingRecord = MockOnboardingRecord()
                given(onboardingRecord).seenPages.willReturn(Set(OnboardingPage.allCases))
                Container.onboardingRecord.register { onboardingRecord }
                let featureSuite = "RootViewWeatherPicksTests.\(UUID().uuidString)"
                let featureDefaults = try #require(UserDefaults(suiteName: featureSuite))
                defer { featureDefaults.removePersistentDomain(forName: featureSuite) }
                Container.optionalFeatureDefaults.register { featureDefaults }
                Container.optionalFeaturePreference.useProduction()
                let locationService = MockLocationService()
                Container.barometerService.register { barometerService }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { weather }.eraseToAnyUnitOfWork() }
                given(historyStore).entries(in: .any).willProduce { interval in
                    DeferredTask { weather.filter { interval.contains($0.timestamp) }.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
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
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "RootViewWeatherPicksTests.\(UUID().uuidString)"))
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
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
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
                Container.optionalFeaturePreference().turnOn(.allWeatherChart)
                let picks: Set<OverlaidSeries> = [.weather(.temperature), .weather(.humidity)]
                var actualHome: [Set<OverlaidSeries>] = []
                var actualHistory: [Set<OverlaidSeries>] = []

                let sut = RootView()
                try await ViewHosting.host(sut) {
                    await Task.megaYield()
                    for key in ["temperatureKey", "humidityKey"] {
                        try await sut.inspection.inspect { view in
                            try view.find(HomeView.self).find(viewWithAccessibilityIdentifier: key).button().tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        actualHome.append(try view.find(OverlaidChart.self).actualView().forward)
                        try view.find(button: "History").tap()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(HistoryView.self)
                        try view.find(button: "Home").tap()
                    }
                    await Task.megaYield()
                    try await sut.inspection.inspect { view in
                        actualHome.append(try view.find(HomeView.self).find(OverlaidChart.self).actualView().forward)
                    }
                }
                // By itself, in the same container, as its picks are state of its own, which can't be read through RootView.
                let history = HistoryView(optionalFeatures: [.allWeatherChart])
                // The poll runs off the main actor, so it holds the inspection rather than the view.
                let inspection = history.inspection
                try await ViewHosting.host(history) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try view.find(viewWithAccessibilityIdentifier: "pressureKey").button().isDisabled() == false else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await inspection.inspect { view in
                        actualHistory.append(try view.find(OverlaidChart.self).actualView().forward)
                        try view.find(viewWithAccessibilityIdentifier: "pressureKey").button().tap()
                    }
                    try await inspection.inspect { view in
                        actualHistory.append(try view.find(OverlaidChart.self).actualView().forward)
                    }
                }
                let again = RootView()
                try await ViewHosting.host(again) {
                    await Task.megaYield()
                    try await again.inspection.inspect { view in
                        actualHome.append(try view.find(HomeView.self).find(OverlaidChart.self).actualView().forward)
                    }
                }

                #expect(actualHome == [picks, picks, picks])
                #expect(actualHistory == [[], [.weather(.pressure)]])
            }
        }
    }
}
