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
import LocalNotificationsModule
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Mockable
import OptionalFeatures
import SwiftUI
import Synchronization
import Testing
import UsageAnalytics
import ViewInspector
@testable import PressureUnits
@testable import SettingsFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//

// What VoiceOver says once a flip of the forecast notification's, the sync's or a data switch has
// ended: the very words under the switch or in its place, once, and nothing for where each stood as its
// page opened, where a pass left syncing with no tap, or a data switch that stays on. The announcement
// is made in the same turn of the main actor as the words, so a test waits for the words alone.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewSwitchAnnouncementTests {
    @Test(arguments: [
        (
            NotificationPermission.denied,
            "On, but notifications are off for Headfront. Turn them on in your iPhone's Settings to get these."
        ),
        (.allowed, "On. Once a day at most for each kind of pain you log.")
    ])
    func turningOnTheForecastNotificationAnnouncesWhereItStands(answer: NotificationPermission, expectedWords: String) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification)
                    .isOn.willReturn(false)
                    .turnOn().willProduce { DeferredTask { answer }.eraseToAnyUnitOfWork() }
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
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    verify(announcements).announce(.any).called(.never)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "matchNotificationSwitch").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(announcements)
                    .announce(.value(expectedWords)).called(.once)
                    .announce(.any).called(.once)
            }
        }
    }

    @Test(arguments: [
        (false, "Off. No notification goes out."),
        (true, "On. Once a day at most for each kind of pain you log.")
    ])
    func openingTheNotificationsPageAnnouncesNothing(isOn: Bool, expectedWords: String) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(isOn)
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
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(announcements).announce(.any).called(.never)
            }
        }
    }

    @Test(arguments: [
        (SyncStatus.off, SyncStatus.syncing, "Syncing with your other devices."),
        (.off, .waitingForKey, "Starts once your devices share their key."),
        (.off, .noAccount, "Not syncing: this iPhone isn't signed in to iCloud. Everything still works on this iPhone."),
        (.off, .notSyncing(.iCloudFull), "Not syncing: iCloud is full. Everything still works on this iPhone."),
        (
            .off, .notSyncing(.offline),
            "Not syncing: iCloud can't be reached right now. Everything still works on this iPhone. Headfront tries again later."
        ),
        (
            .off, .notSyncing(.otherAccount),
            "Not syncing: this iPhone is signed in to another iCloud account. Turn sync off and on to sync with it. "
                + "Everything still works on this iPhone."
        ),
        (
            .off, .notSyncing(.restricted),
            "Not syncing: a restriction on this iPhone, such as Screen Time, keeps Headfront from iCloud. Everything still works on this iPhone."
        ),
        (
            .off, .notSyncing(.unavailable),
            "Not syncing: iCloud isn't available right now. Everything still works on this iPhone. Headfront tries again later."
        ),
        (.syncing, .off, "Off. Your log and history stay on this iPhone.")
    ])
    func flippingTheSyncSwitchAnnouncesTheStatusItEndsIn(before: SyncStatus, after: SyncStatus, expectedWords: String) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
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
                    .status.willReturn(before)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                    .setEnabled(.value(before == .off)).willProduce { _ in DeferredTask { after }.eraseToAnyUnitOfWork() }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsSync").button().tap()
                    }
                    verify(announcements).announce(.any).called(.never)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "syncSwitch").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(announcements)
                    .announce(.value(expectedWords)).called(.once)
                    .announce(.any).called(.once)
            }
        }
    }

    // The first pass of the launch, which the settings start themselves, then one the app runs as it comes
    // to the front: each shows, and neither is anything the person asked for.
    @Test(arguments: [
        (SyncStatus.syncing, "Syncing with your other devices."),
        (.waitingForKey, "Starts once your devices share their key."),
        (.noAccount, "Not syncing: this iPhone isn't signed in to iCloud. Everything still works on this iPhone."),
        (.notSyncing(.iCloudFull), "Not syncing: iCloud is full. Everything still works on this iPhone."),
        (
            .notSyncing(.offline),
            "Not syncing: iCloud can't be reached right now. Everything still works on this iPhone. Headfront tries again later."
        ),
        (
            .notSyncing(.otherAccount),
            "Not syncing: this iPhone is signed in to another iCloud account. Turn sync off and on to sync with it. "
                + "Everything still works on this iPhone."
        ),
        (
            .notSyncing(.restricted),
            "Not syncing: a restriction on this iPhone, such as Screen Time, keeps Headfront from iCloud. Everything still works on this iPhone."
        ),
        (
            .notSyncing(.unavailable),
            "Not syncing: iCloud isn't available right now. Everything still works on this iPhone. Headfront tries again later."
        ),
        (.off, "Off. Your log and history stay on this iPhone.")
    ])
    func aPassThatEndsWithNoTapAnnouncesNothing(status: SyncStatus, expectedWords: String) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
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
                let (updates, update) = AsyncStream.makeStream(of: SyncStatus.self)
                let deviceSync = MockDeviceSync()
                given(deviceSync)
                    .status.willReturn(nil)
                    .statusUpdates().willReturn(updates)
                    .run().willProduce { DeferredTask { status }.eraseToAnyUnitOfWork() }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let otherStatus = status == .syncing ? SyncStatus.off : .syncing
                let otherWords = status == .syncing ? "Off. Your log and history stay on this iPhone." : "Syncing with your other devices."

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsSync").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    update.yield(otherStatus)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: otherWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    update.yield(status)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(deviceSync).setEnabled(.any).called(.never)
                verify(announcements).announce(.any).called(.never)
            }
        }
    }

    // A pass that ends while the change runs says nothing of it: neither shown nor announced, and the
    // change's own answer still comes.
    @Test func aPassThatEndsWhileTheSyncSwitchChangesIsNotAnnouncedAndLeavesTheChangesAnswer() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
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
                let pass = SingleValueSubject<SyncStatus>()
                let asks = Mutex(0)
                let changeStarted = SingleValueSubject<Void>()
                let change = SingleValueSubject<SyncStatus>()
                let deviceSync = MockDeviceSync()
                given(deviceSync)
                    .status.willReturn(.off)
                    .statusUpdates().willProduce {
                        AsyncStream {
                            let ask = asks.withLock { asks in
                                asks += 1
                                return asks
                            }
                            // One status, then none until the settings go away.
                            return try? await (ask == 1 ? pass : SingleValueSubject<SyncStatus>()).execute()
                        }
                    }
                    .setEnabled(.value(true)).willProduce { _ in
                        DeferredTask {
                            try? changeStarted.send()
                            return try await change.execute()
                        }.eraseToAnyUnitOfWork()
                    }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedWords = "Syncing with your other devices."
                var whileChanging: String?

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
                    try await changeStarted.execute()
                    try pass.send(.notSyncing(.offline))
                    // The settings ask for the next status only once done with this one.
                    try await wait(until: asks.withLock { $0 } == 2, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        whileChanging = try view.find(viewWithAccessibilityIdentifier: "syncStatus").find(ViewType.Text.self).string()
                    }
                    verify(announcements).announce(.any).called(.never)
                    try change.send(.syncing)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                #expect(whileChanging == "Checking…")
                verify(deviceSync).setEnabled(.value(true)).called(.once)
                verify(announcements)
                    .announce(.value(expectedWords)).called(.once)
                    .announce(.any).called(.once)
            }
        }
    }

    // The access is read again as the switch is turned back on. Still allowed, the switch says its own
    // value; gone, the switch goes with it, and the words in its place are announced.
    @Test(arguments: [
        (CalendarAccess.allowed, "Headfront uses how busy each day of your calendar is.", false),
        (.refused, "Calendar access is off. You can turn it on in the Settings app, under Headfront.", true),
        (.restricted, "Calendar access is turned off by a restriction on this iPhone, such as Screen Time.", true)
    ])
    func turningTheCalendarBackOnAnnouncesOnlyThatItsAccessIsGone(
        access: CalendarAccess, expectedWords: String, isAnnounced: Bool
    ) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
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
                let current = Mutex(CalendarAccess.allowed)
                let calendarService = MockCalendarService()
                given(calendarService).access.willProduce { current.withLock { $0 } }
                Container.calendarService.register { calendarService }
                let calendarUse = MockCalendarUsePreference()
                given(calendarUse)
                    .isOn.willReturn(false)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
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
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    current.withLock { $0 = access }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "calendarUseSwitch").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(announcements)
                    .announce(.value(expectedWords)).called(isAnnounced ? .once : .never)
                    .announce(.any).called(isAnnounced ? .once : .never)
            }
        }
    }

    @Test(arguments: [
        ("healthUseSwitch", HealthFeatureAccess.unavailable, MedicationAccess.shared(count: 2), "This device keeps no Health data."),
        ("medicationsUseSwitch", .requested, .unavailable, "This device keeps no Health data."),
        ("medicationsUseSwitch", .requested, .noneShared, "No medications shared.")
    ])
    func turningASwitchBackOnThatDoesNotStayAnnouncesTheWordsInItsPlace(
        identifier: String, health: HealthFeatureAccess, medications: MedicationAccess, expectedWords: String
    ) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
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
                given(calendarService).access.willReturn(.notDetermined)
                Container.calendarService.register { calendarService }
                let calendarUse = MockCalendarUsePreference()
                given(calendarUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { _ in } }
                Container.calendarUsePreference.register { calendarUse }
                let healthUse = MockHealthUsePreference()
                given(healthUse)
                    .isOn.willReturn(false)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.healthUsePreference.register { healthUse }
                let medicationUse = MockMedicationUsePreference()
                given(medicationUse)
                    .isOn.willReturn(false)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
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
                let featureReads = Mutex(0)
                let medicationReads = Mutex(0)
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce {
                        DeferredTask {
                            featureReads.withLock { reads in
                                reads += 1
                                return reads == 1 ? HealthFeatureAccess.requested : health
                            }
                        }.eraseToAnyUnitOfWork()
                    }
                    .medicationAccess().willProduce {
                        DeferredTask {
                            medicationReads.withLock { reads in
                                reads += 1
                                return reads == 1 ? MedicationAccess.shared(count: 2) : medications
                            }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                var switchGone: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                            _ = try view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: identifier).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        switchGone = (try? view.find(viewWithAccessibilityIdentifier: identifier)) == nil
                    }
                }

                #expect(switchGone == true)
                verify(announcements)
                    .announce(.value(expectedWords)).called(.once)
                    .announce(.any).called(.once)
            }
        }
    }

    // Turned back on twice: the second time finds out again only once the first has ended.
    @Test(arguments: [DataUseSwitched.Source.health, .medications])
    func turningASwitchBackOnThatStaysAnnouncesNothing(source: DataUseSwitched.Source) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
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
                given(calendarService).access.willReturn(.notDetermined)
                Container.calendarService.register { calendarService }
                let calendarUse = MockCalendarUsePreference()
                given(calendarUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { _ in } }
                Container.calendarUsePreference.register { calendarUse }
                let healthUse = MockHealthUsePreference()
                given(healthUse)
                    .isOn.willReturn(false)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.healthUsePreference.register { healthUse }
                let medicationUse = MockMedicationUsePreference()
                given(medicationUse)
                    .isOn.willReturn(false)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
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
                let featureReads = Mutex(0)
                let medicationReads = Mutex(0)
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce {
                        DeferredTask {
                            featureReads.withLock { reads in
                                reads += 1
                                return reads == 1 ? HealthFeatureAccess.requested : .requested
                            }
                        }.eraseToAnyUnitOfWork()
                    }
                    .medicationAccess().willProduce {
                        DeferredTask {
                            medicationReads.withLock { reads in
                                reads += 1
                                return reads == 1 ? MedicationAccess.shared(count: 2) : .shared(count: 1)
                            }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                @Sendable func reads() -> Int {
                    source == .health ? featureReads.withLock { $0 } : medicationReads.withLock { $0 }
                }

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                            _ = try view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    // On, off and on again.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: source.identifier("UseSwitch")).button().tap()
                    }
                    try await wait(until: reads() == 2, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: source.identifier("UseSwitch")).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: source.identifier("UseSwitch")).button().tap()
                    }
                    try await wait(until: reads() == 3, timeout: .seconds(5))
                }

                verify(announcements).announce(.any).called(.never)
            }
        }
    }
}
