import Afluent
import AfluentTesting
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
// The sync section against a mocked device sync: the words for where syncing stands, a pass run
// once when none has ended this launch, and the switch turning syncing off and on. A wait polls the
// inspection until the words show, as the work runs in the view's task.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewSyncTests {
    @Test(arguments: [
        (SyncStatus.syncing, true, "Syncing with your other devices."),
        (.off, false, "Off. Your log and history stay on this iPhone."),
        (.waitingForKey, true, "Starts once your devices share their key."),
        (.noAccount, true, "Not syncing: this iPhone isn't signed in to iCloud. Everything still works on this iPhone."),
        (.notSyncing(.iCloudFull), true, "Not syncing: iCloud is full. Everything still works on this iPhone."),
        (
            .notSyncing(.offline),
            true,
            "Not syncing: iCloud can't be reached right now. Everything still works on this iPhone. Headfront tries again later."
        ),
        (
            .notSyncing(.otherAccount),
            true,
            "Not syncing: this iPhone is signed in to another iCloud account. Turn sync off and on to sync with it. "
                + "Everything still works on this iPhone."
        ),
        (
            .notSyncing(.restricted),
            true,
            "Not syncing: a restriction on this iPhone, such as Screen Time, keeps Headfront from iCloud. Everything still works on this iPhone."
        ),
        (
            .notSyncing(.unavailable),
            true,
            "Not syncing: iCloud isn't available right now. Everything still works on this iPhone. Headfront tries again later."
        )
    ])
    func whereSyncingStandsShowsInWordsWithTheSwitchAndNoPassRuns(status: SyncStatus, expectedOn: Bool, expectedWords: String) async throws {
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
                let expectedWhat = "Keeps your log and pressure history the same on each device signed in to your iCloud account, "
                    + "sealed so only your devices can read them."
                var actualWhat: String?
                var actualWords: String?
                var actualOn: Bool?
                var actualDisabled: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsSync").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualWhat = try view.find(text: expectedWhat).string()
                        actualWords = try view.find(viewWithAccessibilityIdentifier: "syncStatus").find(ViewType.Text.self).string()
                        let row = try view.find(viewWithAccessibilityIdentifier: "syncSwitch").button()
                        actualOn = try row.accessibilityValue().string() == "On"
                        actualDisabled = row.isDisabled()
                    }
                }

                #expect(actualWhat == expectedWhat)
                #expect(actualWords == expectedWords)
                #expect(actualOn == expectedOn)
                #expect(actualDisabled == false)
                verify(deviceSync).run().called(.never)
            }
        }
    }

    @Test func beforeAnyPassHasEndedTheSectionChecksOnceAndShowsWhereSyncingStands() async throws {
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
                let release = SingleValueSubject<Void>()
                let deviceSync = MockDeviceSync()
                given(deviceSync)
                    .status.willReturn(nil)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                    .run().willProduce {
                        DeferredTask<SyncStatus> {
                            try await release.execute()
                            return .notSyncing(.iCloudFull)
                        }.eraseToAnyUnitOfWork()
                    }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedBefore = "Checking…"
                let expectedAfter = "Not syncing: iCloud is full. Everything still works on this iPhone."
                var actualBefore: String?
                var disabledBefore: Bool?
                var disabledAfter: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsSync").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualBefore = try view.find(viewWithAccessibilityIdentifier: "syncStatus").find(ViewType.Text.self).string()
                        disabledBefore = try view.find(viewWithAccessibilityIdentifier: "syncSwitch").button().isDisabled()
                    }
                    try release.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedAfter) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        disabledAfter = try view.find(viewWithAccessibilityIdentifier: "syncSwitch").button().isDisabled()
                    }
                }

                #expect(actualBefore == expectedBefore)
                #expect(disabledBefore == true)
                #expect(disabledAfter == false)
                verify(deviceSync).run().called(.once)
            }
        }
    }

    @Test func turningTheSwitchOffStopsSyncingAndSaysTheLogStaysOnThisIPhone() async throws {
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
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                    .setEnabled(.any).willProduce { enabled in
                        DeferredTask<SyncStatus> { enabled ? .syncing : .off }.eraseToAnyUnitOfWork()
                    }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedWords = "Off. Your log and history stay on this iPhone."
                var actualOn: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsSync").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "syncSwitch").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualOn = try view.find(viewWithAccessibilityIdentifier: "syncSwitch").button().accessibilityValue().string() == "On"
                    }
                }

                #expect(actualOn == false)
                verify(deviceSync).setEnabled(.value(false)).called(.once)
                verify(deviceSync).setEnabled(.value(true)).called(.never)
            }
        }
    }

    @Test func turningTheSwitchOnAgainSyncsAndSaysWhereSyncingStands() async throws {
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
                    .status.willReturn(.off)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                    .setEnabled(.any).willProduce { enabled in
                        DeferredTask<SyncStatus> { enabled ? .noAccount : .off }.eraseToAnyUnitOfWork()
                    }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedWords = "Not syncing: this iPhone isn't signed in to iCloud. Everything still works on this iPhone."
                var actualOn: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsSync").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "syncSwitch").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualOn = try view.find(viewWithAccessibilityIdentifier: "syncSwitch").button().accessibilityValue().string() == "On"
                    }
                }

                #expect(actualOn == true)
                verify(deviceSync).setEnabled(.value(true)).called(.once)
            }
        }
    }

    // The app runs a pass each time it comes to the front, which may end while the settings show:
    // the words follow it.
    @Test func aPassThatEndsWhileTheSettingsShowUpdatesTheWords() async throws {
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
                let (updates, continuation) = AsyncStream.makeStream(of: SyncStatus.self)
                let deviceSync = MockDeviceSync()
                given(deviceSync)
                    .status.willReturn(.syncing)
                    .statusUpdates().willReturn(updates)
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedBefore = "Syncing with your other devices."
                let expectedAfter = "Not syncing: iCloud can't be reached right now. Everything still works on this iPhone. "
                    + "Headfront tries again later."
                var actualBefore: String?
                var actualAfter: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsSync").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualBefore = try view.find(viewWithAccessibilityIdentifier: "syncStatus").find(ViewType.Text.self).string()
                    }
                    continuation.yield(.notSyncing(.offline))
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedAfter) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualAfter = try view.find(viewWithAccessibilityIdentifier: "syncStatus").find(ViewType.Text.self).string()
                    }
                }
                continuation.finish()

                #expect(actualBefore == expectedBefore)
                #expect(actualAfter == expectedAfter)
                verify(deviceSync).run().called(.never)
            }
        }
    }
}
