import Afluent
import Announcements
import CalendarService
import Clocks
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import DesignSystem
import Foundation
import HealthService
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Mockable
import SharingRecord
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
// The settings on an iPad: each test hosts them with the environment's device name the app's root
// sets there, and reads the words that name the device. The iPhone's words are pinned by each
// section's own tests, which host the settings with the environment's default.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewDeviceNameTests {
    @Test(arguments: [
        (SyncStatus.off, "Off. Your log and history stay on this iPad."),
        (.noAccount, "Not syncing: this iPad isn't signed in to iCloud. Everything still works on this iPad."),
        (.notSyncing(.iCloudFull), "Not syncing: iCloud is full. Everything still works on this iPad."),
        (
            .notSyncing(.otherAccount),
            "Not syncing: this iPad is signed in to another iCloud account. Turn sync off and on to sync with it. "
                + "Everything still works on this iPad."
        ),
        (
            .notSyncing(.restricted),
            "Not syncing: a restriction on this iPad, such as Screen Time, keeps Headfront from iCloud. Everything still works on this iPad."
        )
    ])
    func onAnIPadWhereSyncingStandsNamesTheIPad(status: SyncStatus, expectedWords: String) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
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
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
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
                    .status.willReturn(status)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                var actualWords: String?

                let sut = SettingsView()
                try await ViewHosting.host(sut.environment(\.deviceName, "iPad")) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsSync").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualWords = try view.find(viewWithAccessibilityIdentifier: "syncStatus").find(ViewType.Text.self).string()
                    }
                }

                #expect(actualWords == expectedWords)
            }
        }
    }

    @Test func onAnIPadTheCalendarHealthAndUsageAnalyticsPagesNameTheIPad() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willReturn(nil)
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
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.restricted)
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
                let expectedCalendarWhy = "Headfront can learn whether busy days come before your pain. "
                    + "It reads only how busy each day is, on this iPad, and never what's on it."
                let expectedCalendarAnswer = "Calendar access is turned off by a restriction on this iPad, such as Screen Time."
                let expectedHealthWhy = "Headfront can learn whether your sleep, heart, activity, cycle and mood come before your "
                    + "pain. It reads them from the Health app on this iPad and keeps nothing."
                let expectedAnalytics = "On. The notes go from this iPad to PostHog, Sentry and Axiom, the services Headfront uses"
                    + " to see how it's used and what went wrong, with nothing that identifies you. They're never sold."
                var actualCalendarWhy: String?
                var actualCalendarAnswer: String?
                var actualHealthWhy: String?
                var actualAnalytics: String?

                let sut = SettingsView()
                try await ViewHosting.host(sut.environment(\.deviceName, "iPad")) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualCalendarWhy = try view.find(text: expectedCalendarWhy).string()
                        actualCalendarAnswer = try view.find(viewWithAccessibilityIdentifier: "calendarAnswer").find(ViewType.Text.self).string()
                        actualHealthWhy = try view.find(text: expectedHealthWhy).string()
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualAnalytics = try view.find(viewWithAccessibilityIdentifier: "analyticsStatus").find(ViewType.Text.self).string()
                    }
                }

                #expect(actualCalendarWhy == expectedCalendarWhy)
                #expect(actualCalendarAnswer == expectedCalendarAnswer)
                #expect(actualHealthWhy == expectedHealthWhy)
                #expect(actualAnalytics == expectedAnalytics)
            }
        }
    }
}
