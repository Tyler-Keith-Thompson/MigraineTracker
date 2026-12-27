import Afluent
import Announcements
import CalendarService
import Clocks
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Mockable
import OptionalFeatures
import PressureUnits
import SwiftUI
import Testing
import UsageAnalytics
import ViewInspector
@testable import SettingsFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The credit the weather's and the air's licence asks for, found by its words and each link by its
// accessibility identifier.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewDataSourcesTests {
    @Test func theSettingsCreditOpenMeteoAndTheCAMSAirQualityDataWithALinkToEachAndToTheirLicence() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.announcementService.useProduction()
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours).quietHours.willReturn(.standard)
                Container.quietHoursPreference.register { quietHours }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let riskService = MockMigraineRiskService()
                given(riskService).dayAheadPrecision().willProduce {
                    DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.notDetermined)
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
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedTexts = [
                    "Data sources",
                    "Weather data by Open-Meteo.com.",
                    "Air quality data from the CAMS European air quality forecasts, ENSEMBLE data, by Open-Meteo.com.",
                    "Both are shared under the Creative Commons Attribution 4.0 licence."
                ]
                let expectedLinks = [
                    URL(string: "https://open-meteo.com/"),
                    URL(string: "https://open-meteo.com/en/docs/air-quality-api"),
                    URL(string: "https://creativecommons.org/licenses/by/4.0/")
                ]
                let expectedLabels = ["Visit Open-Meteo.com", "Open the air quality data's page", "Open the licence"]
                var actualTexts: [Bool]?
                var actualLinks: [URL?]?
                var actualLabels: [String]?
                var actualHeader: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAbout").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualTexts = expectedTexts.map { (try? view.find(text: $0)) != nil }
                        let links = try ["weatherDataSource", "airQualityDataSource", "dataLicence"].map {
                            try view.find(viewWithAccessibilityIdentifier: $0).link()
                        }
                        actualLinks = try links.map { try $0.url() }
                        actualLabels = try links.map { try $0.accessibilityLabel().string() }
                        actualHeader = try view.find(text: "Data sources").accessibilityTraits().contains(.isHeader)
                    }
                }

                #expect(actualTexts == [true, true, true, true])
                #expect(actualLinks == expectedLinks)
                #expect(actualLabels == expectedLabels)
                #expect(actualHeader == true)
            }
        }
    }
}
