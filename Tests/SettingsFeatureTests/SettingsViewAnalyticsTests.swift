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
import SharingRecord
import OptionalFeatures
import SwiftUI
import SwiftUITracking
import Testing
import TrackerTesting
import UsageAnalytics
import ViewInspector
@testable import PressureUnits
@testable import SettingsFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The usage analytics section against the real client, over a defaults suite of the test's own
// (named after it and unique to the run) and a mocked destination, its switch row found by its
// identifier. What the screen tracks is read through a recording tracker the test sets in the
// environment, beside a mocked client, which plays no part there. The tracker records whatever is
// tracked; the client's consent is what keeps an event from being recorded while usage analytics
// is off (UsageAnalyticsTests).
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewAnalyticsTests {
    @Test func usageAnalyticsShowsOffUntilThePersonTurnsItOnAndSaysWhatIsAndIsNeverNoted() async throws {
        let suiteName = "SettingsViewAnalyticsTests.off.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let destination = MockAnalyticsDestination()
                given(destination).receive(.any).willProduce { _ in DeferredTask {} }
                Container.analyticsDefaults.register { defaults }
                Container.analyticsDestination.register { destination }
                Container.analyticsServerDestination.useProduction()
                Container.analyticsRecordStore.register { nil }
                Container.analyticsClient.useProduction()
                Container.announcementService.useProduction()
                Container.sharingRecordStore.useProduction()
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
                let analytics = Container.analyticsClient()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                given(unitPreference).setUnit(.any).willReturn()
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                given(temperaturePreference).setUnit(.any).willReturn()
                Container.temperatureUnitPreference.register { temperaturePreference }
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
                let expectedWhat = "Notes how you use Headfront: which screens you open, whether you finished the "
                    + "introduction, the units you pick, and whether you turn on sync or let Headfront use your calendar, "
                    + "Health data or medications. It also notes what went wrong and, at times, more of what "
                    + "Headfront does, such as how long its work takes. "
                    + "Never your migraines or other pain, what came before them, the air pressure, your "
                    + "location, your Health data or your risk."
                var actualWhat: String?
                var actualWords: String?
                var actualValue: String?
                var actualLabel: String?
                var headerIsHeader: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualWhat = try view.find(text: expectedWhat).string()
                        // The page's title; the list's row under it says the same, as a button.
                        headerIsHeader = view.findAll(ViewType.Text.self) { try $0.string() == "Help improve Headfront" }
                            .contains { (try? $0.accessibilityTraits().contains(.isHeader)) == true }
                        actualWords = try view.find(viewWithAccessibilityIdentifier: "analyticsStatus").find(ViewType.Text.self).string()
                        let row = try view.find(viewWithAccessibilityIdentifier: "analyticsSwitch").button()
                        actualValue = try row.accessibilityValue().string()
                        actualLabel = try row.accessibilityLabel().string()
                    }
                }
                let actualGranted = analytics.isGranted
                await analytics.finish()

                #expect(actualWhat == expectedWhat)
                #expect(headerIsHeader == true)
                #expect(actualWords == "Off. Nothing is noted.")
                #expect(actualValue == "Off")
                #expect(actualLabel == "Share how you use Headfront")
                #expect(actualGranted == false)
            }
        }
    }

    @Test func aPersonWhoOptedInSeesItOnAndThatTheNotesStayOnTheIPhone() async throws {
        let suiteName = "SettingsViewAnalyticsTests.on.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        try await withMainSerialExecutor {
            try await withTestContainer {
                let destination = MockAnalyticsDestination()
                given(destination).receive(.any).willProduce { _ in DeferredTask {} }
                Container.analyticsDefaults.register { defaults }
                Container.analyticsDestination.register { destination }
                Container.analyticsServerDestination.useProduction()
                Container.analyticsRecordStore.register { nil }
                Container.analyticsClient.useProduction()
                Container.announcementService.useProduction()
                Container.sharingRecordStore.useProduction()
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
                let analytics = Container.analyticsClient()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                given(unitPreference).setUnit(.any).willReturn()
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                given(temperaturePreference).setUnit(.any).willReturn()
                Container.temperatureUnitPreference.register { temperaturePreference }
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
                let expectedWords = "On. The notes go from this iPhone to PostHog, Sentry and Axiom, the services Headfront uses"
                    + " to see how it's used and what went wrong, with nothing that identifies you. They're never sold."
                var actualWords: String?
                var actualValue: String?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualWords = try view.find(viewWithAccessibilityIdentifier: "analyticsStatus").find(ViewType.Text.self).string()
                        actualValue = try view.find(viewWithAccessibilityIdentifier: "analyticsSwitch").button().accessibilityValue().string()
                    }
                }
                let actualGranted = analytics.isGranted
                await analytics.finish()

                #expect(actualWords == expectedWords)
                #expect(actualValue == "On")
                #expect(actualGranted == true)
            }
        }
    }

    @Test func tappingTheSwitchTurnsUsageAnalyticsOnThenOffAgain() async throws {
        let suiteName = "SettingsViewAnalyticsTests.switch.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let destination = MockAnalyticsDestination()
                given(destination).receive(.any).willProduce { _ in DeferredTask {} }
                Container.analyticsDefaults.register { defaults }
                Container.analyticsDestination.register { destination }
                Container.analyticsServerDestination.useProduction()
                Container.analyticsRecordStore.register { nil }
                Container.analyticsClient.useProduction()
                Container.announcementService.useProduction()
                Container.sharingRecordStore.useProduction()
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
                let analytics = Container.analyticsClient()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                given(unitPreference).setUnit(.any).willReturn()
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                given(temperaturePreference).setUnit(.any).willReturn()
                Container.temperatureUnitPreference.register { temperaturePreference }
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
                var valueAfterOn: String?
                var valueAfterOff: String?
                var grantedAfterOn: Bool?
                var grantedAfterOff: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "analyticsSwitch").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        valueAfterOn = try view.find(viewWithAccessibilityIdentifier: "analyticsSwitch").button().accessibilityValue().string()
                        grantedAfterOn = analytics.isGranted
                        try view.find(viewWithAccessibilityIdentifier: "analyticsSwitch").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        valueAfterOff = try view.find(viewWithAccessibilityIdentifier: "analyticsSwitch").button().accessibilityValue().string()
                        grantedAfterOff = analytics.isGranted
                    }
                }
                let actualGranted = analytics.isGranted
                await analytics.finish()

                #expect(valueAfterOn == "On")
                #expect(valueAfterOff == "Off")
                #expect(grantedAfterOn == true)
                #expect(grantedAfterOff == false)
                #expect(actualGranted == false)
            }
        }
    }

    @Test func eachUnitPickedIsTrackedByItsName() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    let analytics = MockAnalyticsClient()
                    given(analytics).isGranted.willReturn(true)
                    Container.analyticsClient.register { analytics }
                    Container.announcementService.useProduction()
                    Container.sharingRecordStore.useProduction()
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
                    given(unitPreference).unit.willReturn(.inchesOfMercury)
                    given(unitPreference).setUnit(.any).willReturn()
                    Container.pressureUnitPreference.register { unitPreference }
                    let mainKind = MockMainPainKindPreference()
                    given(mainKind).kind.willReturn(.migraine)
                    Container.mainPainKindPreference.register { mainKind }
                    let temperaturePreference = MockTemperatureUnitPreference()
                    given(temperaturePreference).unit.willReturn(.fahrenheit)
                    given(temperaturePreference).setUnit(.any).willReturn()
                    Container.temperatureUnitPreference.register { temperaturePreference }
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

                    let sut = SettingsView()
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        // Its page, pushed from the list.
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "settingsUnits").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Hectopascals (hPa)").tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Celsius (°C)").tap()
                        }
                    }
                }
            }
            let expectedPressure = [PressureUnitPicked(unit: .hectopascals)]
            let expectedTemperature = [TemperatureUnitPicked(unit: .celsius)]

            let actualPressure = tracked.events(of: PressureUnitPicked.self)
            let actualTemperature = tracked.events(of: TemperatureUnitPicked.self)
            #expect(actualPressure == expectedPressure)
            #expect(actualTemperature == expectedTemperature)
        }
    }

    @Test func turningSyncOffIsTracked() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    let analytics = MockAnalyticsClient()
                    given(analytics).isGranted.willReturn(true)
                    Container.analyticsClient.register { analytics }
                    Container.announcementService.useProduction()
                    Container.sharingRecordStore.useProduction()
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
                    given(unitPreference).unit.willReturn(.inchesOfMercury)
                    given(unitPreference).setUnit(.any).willReturn()
                    Container.pressureUnitPreference.register { unitPreference }
                    let mainKind = MockMainPainKindPreference()
                    given(mainKind).kind.willReturn(.migraine)
                    Container.mainPainKindPreference.register { mainKind }
                    let temperaturePreference = MockTemperatureUnitPreference()
                    given(temperaturePreference).unit.willReturn(.fahrenheit)
                    given(temperaturePreference).setUnit(.any).willReturn()
                    Container.temperatureUnitPreference.register { temperaturePreference }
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
                    given(deviceSync).setEnabled(.any).willProduce { _ in DeferredTask { SyncStatus.off }.eraseToAnyUnitOfWork() }

                    let sut = SettingsView()
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        // Its page, pushed from the list.
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "settingsSync").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "syncSwitch").button().tap()
                        }
                        while (try? await sut.inspection.inspect { view in
                            _ = try view.find(text: "Off. Your log and history stay on this iPhone.")
                        }) == nil {
                            await Task.yield()
                        }
                    }
                }
            }
            let expected = [SyncSwitched(enabled: false)]

            let actual = tracked.events(of: SyncSwitched.self)
            #expect(actual == expected)
        }
    }
}
