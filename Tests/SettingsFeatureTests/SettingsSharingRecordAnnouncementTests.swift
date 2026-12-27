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
import SharingRecord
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

// What VoiceOver says once the person deletes the record of what Headfront shared, or starts a new
// anonymous ID: the very words the page shows, and nothing as the page opens. A deletion's announcement
// is made in the same turn of the main actor as its words, so a test waits for the words alone.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsSharingRecordAnnouncementTests {
    @Test func deletingTheRecordAnnouncesThatItIsDeletedAndSaysSoUntilTheNextAction() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"{"event":"sync_switched"}"#.utf8)
                )
                let store = MockSharingRecordStore()
                given(store)
                    .items().willProduce { DeferredTask { [event] }.eraseToAnyUnitOfWork() }
                    .removeAll().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.sharingRecordStore.register { store }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let current = Mutex<UUID?>(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willProduce { current.withLock { $0 } }
                    .startNewAnonymousID().willProduce { current.withLock { $0 = UUID(uuidString: "11111111-2222-4333-8444-555555555555") } }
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
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedWords = "Record deleted"
                var shownAfterNextAction = true

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "sharedDelete") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDelete").button().tap()
                    }
                    verify(announcements).announce(.any).called(.never)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDeleteConfirm").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    verify(announcements)
                        .announce(.value(expectedWords)).called(.once)
                        .announce(.any).called(.once)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedNewAnonymousID").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        shownAfterNextAction = (try? view.find(text: expectedWords)) != nil
                    }
                }

                #expect(!shownAfterNextAction)
            }
        }
    }

    @Test func aRecordThatCantBeDeletedAnnouncesSoEachTimeThePersonTries() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"{"event":"sync_switched"}"#.utf8)
                )
                let store = MockSharingRecordStore()
                given(store)
                    .items().willProduce { DeferredTask { [event] }.eraseToAnyUnitOfWork() }
                    .removeAll().willProduce { DeferredTask { () throws in throw SharingRecordError.cannotSave }.eraseToAnyUnitOfWork() }
                Container.sharingRecordStore.register { store }
                let announcements = MockAnnouncementService()
                let said = Mutex<[String]>([])
                given(announcements).announce(.any).willProduce { words in said.withLock { $0.append(words) } }
                Container.announcementService.register { announcements }
                let current = Mutex<UUID?>(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willProduce { current.withLock { $0 } }
                    .startNewAnonymousID().willProduce { current.withLock { $0 = UUID(uuidString: "11111111-2222-4333-8444-555555555555") } }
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
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedWords = "That wasn't deleted. Try again."

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "sharedDelete") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDelete").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDeleteConfirm").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    verify(announcements).announce(.value(expectedWords)).called(.once)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDeleteConfirm").button().tap()
                    }
                    try await wait(until: said.withLock { $0 } == [expectedWords, expectedWords], timeout: .seconds(5))
                }

                verify(store).removeAll().called(.exactly(2))
            }
        }
    }

    @Test func startingANewAnonymousIDIsAnnouncedAndSaysSoUntilTheNextAction() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"{"event":"sync_switched"}"#.utf8)
                )
                let store = MockSharingRecordStore()
                given(store)
                    .items().willProduce { DeferredTask { [event] }.eraseToAnyUnitOfWork() }
                Container.sharingRecordStore.register { store }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let current = Mutex<UUID?>(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willProduce { current.withLock { $0 } }
                    .startNewAnonymousID().willProduce { current.withLock { $0 = UUID(uuidString: "11111111-2222-4333-8444-555555555555") } }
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
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedWords = "New anonymous ID started"
                var shown: Bool?
                var shownAfterNextAction = true

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "sharedDelete") }) != nil,
                        timeout: .seconds(5)
                    )
                    verify(announcements).announce(.any).called(.never)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedNewAnonymousID").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        shown = (try? view.find(text: expectedWords)) != nil
                        try view.find(viewWithAccessibilityIdentifier: "sharedDelete").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        shownAfterNextAction = (try? view.find(text: expectedWords)) != nil
                    }
                }

                #expect(shown == true)
                #expect(!shownAfterNextAction)
                verify(analytics).startNewAnonymousID().called(.once)
                verify(announcements)
                    .announce(.value(expectedWords)).called(.once)
                    .announce(.any).called(.once)
            }
        }
    }

    // The deletion runs on without the settings, whose wait for it says nothing once cancelled.
    @Test func aDeletionStillRunningAsThePersonLeavesTheSettingsFinishesAndAnnouncesNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"{"event":"sync_switched"}"#.utf8)
                )
                let deletionStarted = SingleValueSubject<Void>()
                let deletionEnds = SingleValueSubject<Void>()
                let store = MockSharingRecordStore()
                given(store)
                    .items().willProduce { DeferredTask { [event] }.eraseToAnyUnitOfWork() }
                    .removeAll().willProduce {
                        DeferredTask {
                            try? deletionStarted.send()
                            try await deletionEnds.execute()
                        }.eraseToAnyUnitOfWork()
                    }
                Container.sharingRecordStore.register { store }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willReturn(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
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
                let left = SingleValueSubject<Void>()
                let calendarUse = MockCalendarUsePreference()
                given(calendarUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { $0.onTermination = { _ in try? left.send() } } }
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
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "sharedDelete") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDelete").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDeleteConfirm").button().tap()
                    }
                    try await deletionStarted.execute()
                }

                // Sent as the settings' tasks are cancelled, so the deletion ends after they went away.
                try await left.execute()
                try deletionEnds.send()
                // The model holds the deletion for whoever comes back. The settings' own wait resumes in the same
                // turn as this one, so an empty turn of the main actor, first in first out, comes after it.
                let words = await sut.sharingRecord.finishDeletion()
                await Task { @MainActor in }.value

                #expect(words == "Record deleted")
                verify(store).removeAll().called(.once)
                verify(announcements).announce(.any).called(.never)
            }
        }
    }

    // The settings wait for the deletion again as they come back, and the wait they left says nothing.
    @Test func aDeletionStillRunningAcrossTheSourcesPageIsAnnouncedOnce() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"{"event":"sync_switched"}"#.utf8)
                )
                let deletionStarted = SingleValueSubject<Void>()
                let deletionEnds = SingleValueSubject<Void>()
                let store = MockSharingRecordStore()
                given(store)
                    .items().willProduce { DeferredTask { [event] }.eraseToAnyUnitOfWork() }
                    .removeAll().willProduce {
                        DeferredTask {
                            try? deletionStarted.send()
                            try await deletionEnds.execute()
                        }.eraseToAnyUnitOfWork()
                    }
                Container.sharingRecordStore.register { store }
                let announcements = MockAnnouncementService()
                let said = Mutex<[String]>([])
                given(announcements).announce(.any).willProduce { words in said.withLock { $0.append(words) } }
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willReturn(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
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
                let left = SingleValueSubject<Void>()
                let calendarUse = MockCalendarUsePreference()
                given(calendarUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { $0.onTermination = { _ in try? left.send() } } }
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
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "sharedDelete") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDelete").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDeleteConfirm").button().tap()
                    }
                    try await deletionStarted.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAbout").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Sources").tap()
                    }
                    try await left.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Back").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Sources") }) != nil,
                        timeout: .seconds(5)
                    )
                    try deletionEnds.send()
                    try await wait(until: !said.withLock { $0 }.isEmpty, timeout: .seconds(5))
                    // Both waits resume in one turn, so an empty turn of the main actor, first in first out, comes
                    // after them.
                    await Task { @MainActor in }.value
                }

                #expect(said.withLock { $0 } == ["Record deleted"])
                verify(store).removeAll().called(.once)
            }
        }
    }

    @Test func aDeletionThatEndsWhileAnItemsDetailIsOpenClosesItAndSaysSo() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"{"event":"sync_switched"}"#.utf8)
                )
                let deletionStarted = SingleValueSubject<Void>()
                let deletionEnds = SingleValueSubject<Void>()
                let store = MockSharingRecordStore()
                given(store)
                    .items().willProduce { DeferredTask { [event] }.eraseToAnyUnitOfWork() }
                    .removeAll().willProduce {
                        DeferredTask {
                            try? deletionStarted.send()
                            try await deletionEnds.execute()
                        }.eraseToAnyUnitOfWork()
                    }
                Container.sharingRecordStore.register { store }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willReturn(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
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
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedWords = "Record deleted"
                var detailShown = true

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "sharedDelete") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDelete").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDeleteConfirm").button().tap()
                    }
                    try await deletionStarted.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedItem-00000000-0000-4000-8000-000000000001").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "sharedItemSent")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try deletionEnds.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        detailShown = (try? view.find(viewWithAccessibilityIdentifier: "sharedItemSent")) != nil
                    }
                }

                #expect(!detailShown)
                #expect(sut.sharingRecord.opened == nil)
                verify(announcements)
                    .announce(.value(expectedWords)).called(.once)
                    .announce(.any).called(.once)
            }
        }
    }

    // The person's next action, whichever it is, lets go of the failure: the page says one thing at a time.
    @Test(arguments: [
        ("sharedNewAnonymousID", ["That wasn't deleted. Try again.", "New anonymous ID started"]),
        ("sharedRecordSwitch", ["That wasn't deleted. Try again."]),
        ("sharedFilterLogLines", ["That wasn't deleted. Try again."])
    ])
    func aFailedDeletionIsSaidOnlyUntilTheNextAction(identifier: String, expected: [String]) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"{"event":"sync_switched"}"#.utf8)
                )
                let line = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002")),
                    destination: .axiom,
                    kind: .logLine,
                    sentAt: Date(timeIntervalSince1970: 1_797_570_000),
                    json: Data(#"{"message":"A pass failed"}"#.utf8)
                )
                let store = MockSharingRecordStore()
                given(store)
                    .items().willProduce { DeferredTask { [event, line] }.eraseToAnyUnitOfWork() }
                    .removeAll().willProduce { DeferredTask { () throws in throw SharingRecordError.cannotSave }.eraseToAnyUnitOfWork() }
                Container.sharingRecordStore.register { store }
                let announcements = MockAnnouncementService()
                let said = Mutex<[String]>([])
                given(announcements).announce(.any).willProduce { words in said.withLock { $0.append(words) } }
                Container.announcementService.register { announcements }
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .setGranted(.any).willReturn()
                    .anonymousID.willReturn(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
                    .startNewAnonymousID().willReturn()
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
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedWords = "That wasn't deleted. Try again."
                var failureShown = true
                var deletionOffered: Bool?
                var newIDShown: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "sharedDelete") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDelete").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDeleteConfirm").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: identifier).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        failureShown = (try? view.find(text: expectedWords)) != nil
                        deletionOffered = (try? view.find(viewWithAccessibilityIdentifier: "sharedDelete")) != nil
                        newIDShown = (try? view.find(text: "New anonymous ID started")) != nil
                    }
                }

                #expect(!failureShown)
                #expect(deletionOffered == true)
                #expect(newIDShown == (identifier == "sharedNewAnonymousID"))
                #expect(said.withLock { $0 } == expected)
            }
        }
    }
}
