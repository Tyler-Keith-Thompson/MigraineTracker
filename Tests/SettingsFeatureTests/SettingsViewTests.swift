import Afluent
import Announcements
import BarometerService
import CalendarService
import Clocks
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import LocationService
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Mockable
import Onboarding
import OptionalFeatures
import SwiftUI
import Testing
import UsageAnalytics
import ViewInspector
@testable import PressureUnits
@testable import SettingsFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// A row is found by the text it shows and read through its accessibility traits, which is how
// VoiceOver tells the person which unit is picked.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewTests {
    // The real preference, over a defaults suite of the test's own, unique to the run since defaults
    // are shared between processes, and removed when the test ends, so what the screen shows comes
    // from the preference's own default.
    @Test func aPersonWhoHasNotPickedAUnitSeesInchesOfMercurySelected() async throws {
        let suiteName = "SettingsViewTests.notPicked.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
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
                Container.pressureUnitDefaults.register { defaults }
                Container.pressureUnitPreference.useProduction()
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
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                var inchesOfMercurySelected: Bool?
                var hectopascalsSelected: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsUnits").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        inchesOfMercurySelected = try view.find(button: "Inches of mercury (inHg)")
                            .accessibilityTraits().contains(.isSelected)
                        hectopascalsSelected = try view.find(button: "Hectopascals (hPa)")
                            .accessibilityTraits().contains(.isSelected)
                    }
                }

                #expect(inchesOfMercurySelected == true)
                #expect(hectopascalsSelected == false)
            }
        }
    }

    @Test func aPersonWhoPickedHectopascalsSeesThemSelected() async throws {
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
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                var inchesOfMercurySelected: Bool?
                var hectopascalsSelected: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsUnits").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        inchesOfMercurySelected = try view.find(button: "Inches of mercury (inHg)")
                            .accessibilityTraits().contains(.isSelected)
                        hectopascalsSelected = try view.find(button: "Hectopascals (hPa)")
                            .accessibilityTraits().contains(.isSelected)
                    }
                }

                #expect(inchesOfMercurySelected == false)
                #expect(hectopascalsSelected == true)
                verify(unitPreference).setUnit(.any).called(.never)
            }
        }
    }

    // The real preference again: after the tap, a preference made afresh over defaults opened
    // afresh on the same suite, as the next launch makes them, reads the person's pick.
    @Test func tappingHectopascalsSelectsThemAndKeepsThePickForTheNextLaunch() async throws {
        let suiteName = "SettingsViewTests.pickHectopascals.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let reopened = try #require(UserDefaults(suiteName: suiteName))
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
                Container.pressureUnitDefaults.register { defaults }
                Container.pressureUnitPreference.useProduction()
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
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expectedPick = PressureUnit.hectopascals
                var inchesOfMercurySelected: Bool?
                var hectopascalsSelected: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsUnits").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Hectopascals (hPa)").tap()
                    }

                    try await sut.inspection.inspect { view in
                        inchesOfMercurySelected = try view.find(button: "Inches of mercury (inHg)")
                            .accessibilityTraits().contains(.isSelected)
                        hectopascalsSelected = try view.find(button: "Hectopascals (hPa)")
                            .accessibilityTraits().contains(.isSelected)
                    }
                }
                Container.pressureUnitDefaults.register { reopened }
                let actualPick = Container.pressureUnitPreference().unit

                #expect(inchesOfMercurySelected == false)
                #expect(hectopascalsSelected == true)
                #expect(actualPick == expectedPick)
            }
        }
    }

    @Test func tappingEachRowInTurnKeepsEachPick() async throws {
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
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                given(unitPreference).setUnit(.any).willReturn()
                Container.pressureUnitPreference.register { unitPreference }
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
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                var inchesOfMercurySelected: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsUnits").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Hectopascals (hPa)").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Inches of mercury (inHg)").tap()
                    }

                    try await sut.inspection.inspect { view in
                        inchesOfMercurySelected = try view.find(button: "Inches of mercury (inHg)")
                            .accessibilityTraits().contains(.isSelected)
                    }
                }

                #expect(inchesOfMercurySelected == true)
                verify(unitPreference)
                    .setUnit(.value(.hectopascals)).called(.once)
                    .setUnit(.value(.inchesOfMercury)).called(.once)
                    .setUnit(.any).called(2)
            }
        }
    }

    @Test(arguments: [
        ("Inches of mercury (inHg)", "Inches of mercury"),
        ("Hectopascals (hPa)", "Hectopascals")
    ])
    func eachRowSaysItsUnitByNameAlone(title: String, expected: String) async throws {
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
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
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
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                var actual: String?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsUnits").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actual = try view.find(button: title).accessibilityLabel().string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test(arguments: ["Settings", "Pressure unit", "Temperature unit"])
    func theTitleAndTheSectionsAreHeaders(text: String) async throws {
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
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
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
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                var actual: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsUnits").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: text).accessibilityTraits().contains(.isHeader)
                    }
                }

                #expect(actual == true)
            }
        }
    }

    // The onboarding shows in the screen's place from its first page; Skip keeps the record again,
    // which changes nothing, and returns to the settings. Its pages change its own state, which
    // ViewInspector can't reach through this view (a nested view's @State isn't hosted when found
    // through its parent), so OnboardingViewMotionTests and OnboardingViewLocationTests pin that
    // a permission already answered shows the answer rather than asking again.
    @Test func howHeadfrontWorksShowsTheOnboardingAgainAndSkipReturnsToTheSettings() async throws {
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
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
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
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                // Skip counts the pages shown, the motion page only on a device with a barometer.
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                Container.locationService.register { MockLocationService() }
                // The onboarding shown from here passes over nothing, so the log is never read.
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let record = MockOnboardingRecord()
                given(record).markSeen(.any).willReturn()
                Container.onboardingRecord.register { record }
                let onboarding = "Weather is a common migraine trigger"
                // The page the person left, which shows again once the onboarding ends.
                let settings = "How Headfront works"
                var onboardingShown: Bool?
                var settingsWithOnboarding: Bool?
                var settingsAfterSkip: Bool?
                var onboardingAfterSkip: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAbout").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "How Headfront works").tap()
                    }
                    try await sut.inspection.inspect { view in
                        onboardingShown = (try? view.find(text: onboarding)) != nil
                        settingsWithOnboarding = (try? view.find(text: settings)) != nil
                        try view.find(button: "Skip").tap()
                    }
                    try await sut.inspection.inspect { view in
                        settingsAfterSkip = (try? view.find(text: settings)) != nil
                        onboardingAfterSkip = (try? view.find(text: onboarding)) != nil
                    }
                }

                #expect(onboardingShown == true)
                #expect(settingsWithOnboarding == false)
                #expect(settingsAfterSkip == true)
                #expect(onboardingAfterSkip == false)
                // Shown again from here, it showed every page, so Skip keeps every page seen.
                verify(record).markSeen(.value(Set(OnboardingPage.allCases))).called(.once)
            }
        }
    }

    @Test func sourcesListsTheStudiesAndBackReturnsToTheSettings() async throws {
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
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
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
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expectedLinks = 6
                var actualLinks: Int?
                var settingsAfterBack: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAbout").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Sources").tap()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Open Kelman 2007")
                        actualLinks = view.findAll(ViewType.Link.self).count
                        try view.find(button: "Back").tap()
                    }
                    try await sut.inspection.inspect { view in
                        settingsAfterBack = (try? view.find(button: "How Headfront works")) != nil
                    }
                }

                #expect(actualLinks == expectedLinks)
                #expect(settingsAfterBack == true)
            }
        }
    }
}
