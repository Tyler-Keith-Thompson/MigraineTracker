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
import SharingRecord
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
// The record of what Headfront shared, pushed from the "Help improve Headfront" page, over a mocked
// record store and analytics client. The record is read as each page shows, so each test waits for
// what the read shows before acting on it. Days and times are in the locale the host sets, which
// SettingsView hands on, and the simulator's time zone, which the pushed page reads.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewSharingRecordTests {
    @Test func theRowCountsWhatWasSentAndThePageListsItNewestFirstByDayEachOpeningWhatWasSentWithWhatItMeans() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                // 2026-12-18 06:00 and 05:00 UTC, then 2026-12-17 00:00 UTC, newest first as the store
                // reads them.
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"""
                        {
                            "distinct_id": "8b1e2d44",
                            "event": "sync_switched",
                            "properties": {
                                "$lib": "headfront-traffluent",
                                "enabled": true
                            },
                            "timestamp": "2026-12-18T06:00:00.000Z",
                            "uuid": "1111"
                        }
                        """#.utf8)
                )
                let line = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002")),
                    destination: .axiom,
                    kind: .logLine,
                    sentAt: Date(timeIntervalSince1970: 1_797_570_000),
                    json: Data(#"""
                        {
                            "_time": "2026-12-18T05:00:00.000Z",
                            "level": "error",
                            "message": "A pass failed: <private>",
                            "subsystem": "CloudSync"
                        }
                        """#.utf8)
                )
                let screen = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000003")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_465_600),
                    json: Data(#"{"event":"$screen","properties":{"$screen_name":"Home"}}"#.utf8)
                )
                let store = MockSharingRecordStore()
                given(store).items().willProduce { DeferredTask { [event, line, screen] }.eraseToAnyUnitOfWork() }
                Container.sharingRecordStore.register { store }
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willReturn(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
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
                // The host's locale, which SettingsView hands to the page; the time zone, the simulator's.
                let locale = Locale(identifier: "en_US")
                let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: locale.calendar, timeZone: .current)
                let expectedRows = [
                    "Turned sync with your other devices on or off, \(event.sentAt.formatted(time)), to PostHog",
                    "An error Headfront logged, \(line.sentAt.formatted(time)), to Axiom",
                    "Opened a screen, \(screen.sentAt.formatted(time)), to PostHog"
                ]
                let day = Date.FormatStyle(locale: locale, calendar: locale.calendar, timeZone: .current).weekday(.wide).month(.abbreviated).day()
                let expectedDays = [event.sentAt, screen.sentAt].map { day.format($0) }
                let expectedFields = ["event", "distinct_id", "timestamp", "uuid", "enabled", "$lib"]
                var actualCount: String?
                var actualRows: [String] = []
                var actualDays: [String] = []
                var actualTitleIsHeader: Bool?
                var actualFields: [String] = []
                var actualEnabled: [String] = []
                var rawBefore: Bool?
                var actualRaw: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, locale)) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let words = try view.find(viewWithAccessibilityIdentifier: "sharedRecordRowValue").text().string()
                            guard words == "3 sent in the last 30 days" else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualCount = try view.find(viewWithAccessibilityIdentifier: "sharedRecordRowValue").text().string()
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        let rows = view.findAll(ViewType.Button.self) { button in
                            (try? button.accessibilityIdentifier().hasPrefix("sharedItem-")) == true
                        }
                        actualRows = try rows.map { try $0.accessibilityLabel().string() }
                        actualDays = try view.find(viewWithAccessibilityIdentifier: "sharedRecordList")
                            .findAll(ViewType.Text.self) { (try? $0.accessibilityTraits().contains(.isHeader)) == true }
                            .map { try $0.string() }
                        actualTitleIsHeader = view.findAll(ViewType.Text.self) { try $0.string() == "What Headfront has shared" }
                            .contains { (try? $0.accessibilityTraits().contains(.isHeader)) == true }
                        try view.find(viewWithAccessibilityIdentifier: "sharedItem-\(event.id.uuidString)").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        let fields = view.findAll(ViewType.VStack.self) { stack in
                            (try? stack.accessibilityIdentifier().hasPrefix("sharedField-")) == true
                        }
                        actualFields = try fields.map { String(try $0.accessibilityIdentifier().dropFirst("sharedField-".count)) }
                        actualEnabled = try view.find(viewWithAccessibilityIdentifier: "sharedField-enabled")
                            .findAll(ViewType.Text.self).map { try $0.string() }
                        rawBefore = (try? view.find(viewWithAccessibilityIdentifier: "sharedRawJSONText")) != nil
                        try view.find(viewWithAccessibilityIdentifier: "sharedRawJSON").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualRaw = try view.find(viewWithAccessibilityIdentifier: "sharedRawJSONText").text().string()
                    }
                }

                #expect(actualCount == "3 sent in the last 30 days")
                #expect(actualRows == expectedRows)
                #expect(actualDays == expectedDays)
                #expect(actualTitleIsHeader == true)
                #expect(actualFields == expectedFields)
                #expect(actualEnabled == ["enabled", "true", "Whether you turned it on (true) or off (false)."])
                #expect(rawBefore == false)
                #expect(actualRaw == event.prettyJSON)
            }
        }
    }

    @Test func whileSharingIsOffThePageSaysNothingNewIsSentAndStillListsWhatWent() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let line = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002")),
                    destination: .axiom,
                    kind: .logLine,
                    sentAt: Date(timeIntervalSince1970: 1_797_570_000),
                    json: Data(#"""
                        {
                            "_time": "2026-12-18T05:00:00.000Z",
                            "level": "error",
                            "message": "A pass failed: <private>",
                            "subsystem": "CloudSync"
                        }
                        """#.utf8)
                )
                let store = MockSharingRecordStore()
                given(store).items().willProduce { DeferredTask { [line] }.eraseToAnyUnitOfWork() }
                Container.sharingRecordStore.register { store }
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(false)
                    .anonymousID.willReturn(nil)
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
                let expectedStatus = """
                    Off, so nothing new is sent and what was waiting is dropped. A send already under way when it went off \
                    can still arrive. What was sent before stays listed here for 30 days.
                    """
                let expectedID = "None while sharing is off. A new one is drawn at random when you turn it on."
                var actualStatus: String?
                var actualSwitch: String?
                var actualID: String?
                var actualRows = 0
                var chips = 0

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "sharedItem-\(line.id.uuidString)")
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualStatus = try view.find(viewWithAccessibilityIdentifier: "sharedRecordStatus").find(ViewType.Text.self).string()
                        actualSwitch = try view.find(viewWithAccessibilityIdentifier: "sharedRecordSwitch").button().accessibilityValue().string()
                        actualID = try view.find(viewWithAccessibilityIdentifier: "sharedAnonymousID").find(ViewType.Text.self).string()
                        actualRows = view.findAll(ViewType.Button.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedItem-")) == true }.count
                        chips = view.findAll(ViewType.Button.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedFilter")) == true }.count
                    }
                }

                #expect(actualStatus == expectedStatus)
                #expect(actualSwitch == "Off")
                #expect(actualID == expectedID)
                #expect(actualRows == 1)
                #expect(chips == 0)
            }
        }
    }

    @Test func anEmptyRecordSaysNothingWasSentAndOffersNoExportOrDeletion() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let store = MockSharingRecordStore()
                given(store).items().willProduce { DeferredTask { [SharedItem]() }.eraseToAnyUnitOfWork() }
                Container.sharingRecordStore.register { store }
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willReturn(nil)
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
                var actualCount: String?
                var actualList: String?
                var export: Bool?
                var delete: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let words = try view.find(viewWithAccessibilityIdentifier: "sharedRecordRowValue").text().string()
                            guard words == "Nothing in the last 30 days" else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualCount = try view.find(viewWithAccessibilityIdentifier: "sharedRecordRowValue").text().string()
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualList = try view.find(viewWithAccessibilityIdentifier: "sharedRecordList").find(ViewType.Text.self).string()
                        export = (try? view.find(viewWithAccessibilityIdentifier: "sharedExport")) != nil
                        delete = (try? view.find(viewWithAccessibilityIdentifier: "sharedDelete")) != nil
                    }
                }

                #expect(actualCount == "Nothing in the last 30 days")
                #expect(actualList == "Nothing was sent in the last 30 days.")
                #expect(export == false)
                #expect(delete == false)
            }
        }
    }

    @Test func aRecordThatCantBeReadSaysSo() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let store = MockSharingRecordStore()
                given(store).items().willProduce {
                    DeferredTask<[SharedItem]> { throw SharingRecordError.dataKeyUnavailable }.eraseToAnyUnitOfWork()
                }
                Container.sharingRecordStore.register { store }
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willReturn(nil)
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
                var actualCount: String?
                var actualList: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let words = try view.find(viewWithAccessibilityIdentifier: "sharedRecordRowValue").text().string()
                            guard words == "Can't be read now" else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualCount = try view.find(viewWithAccessibilityIdentifier: "sharedRecordRowValue").text().string()
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualList = try view.find(viewWithAccessibilityIdentifier: "sharedRecordList").find(ViewType.Text.self).string()
                    }
                }

                #expect(actualCount == "Can't be read now")
                #expect(actualList == "The record can't be read right now. Try again once this device is unlocked.")
            }
        }
    }

    @Test func theRecordIsDeletedOnlyOnceThePersonConfirms() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                // 2026-12-18 06:00 and 05:00 UTC, then 2026-12-17 00:00 UTC, newest first as the store
                // reads them.
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"""
                        {
                            "distinct_id": "8b1e2d44",
                            "event": "sync_switched",
                            "properties": {
                                "$lib": "headfront-traffluent",
                                "enabled": true
                            },
                            "timestamp": "2026-12-18T06:00:00.000Z",
                            "uuid": "1111"
                        }
                        """#.utf8)
                )
                let line = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002")),
                    destination: .axiom,
                    kind: .logLine,
                    sentAt: Date(timeIntervalSince1970: 1_797_570_000),
                    json: Data(#"""
                        {
                            "_time": "2026-12-18T05:00:00.000Z",
                            "level": "error",
                            "message": "A pass failed: <private>",
                            "subsystem": "CloudSync"
                        }
                        """#.utf8)
                )
                let screen = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000003")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_465_600),
                    json: Data(#"{"event":"$screen","properties":{"$screen_name":"Home"}}"#.utf8)
                )
                let store = MockSharingRecordStore()
                given(store)
                    .items().willProduce { DeferredTask { [event, line, screen] }.eraseToAnyUnitOfWork() }
                    .removeAll().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.sharingRecordStore.register { store }
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willReturn(nil)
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
                var question: String?
                var actualList: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "sharedDelete")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    // Asked, then kept, then asked again and confirmed.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDelete").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        question = try view.find(viewWithAccessibilityIdentifier: "sharedDeleteQuestion").find(ViewType.Text.self).string()
                        try view.find(viewWithAccessibilityIdentifier: "sharedDeleteCancel").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDelete").button().tap()
                    }
                    // Neither asking nor keeping it deletes anything.
                    verify(store).removeAll().called(.never)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedDeleteConfirm").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let words = try view.find(viewWithAccessibilityIdentifier: "sharedRecordList").find(ViewType.Text.self).string()
                            guard words == "Nothing was sent in the last 30 days." else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualList = try view.find(viewWithAccessibilityIdentifier: "sharedRecordList").find(ViewType.Text.self).string()
                    }
                }

                #expect(question == "Delete this record from this device? What was already sent stays with PostHog and Axiom.")
                #expect(actualList == "Nothing was sent in the last 30 days.")
                verify(store).removeAll().called(.once)
            }
        }
    }

    @Test func theChipsNarrowTheListToOneKind() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                // 2026-12-18 06:00 and 05:00 UTC, then 2026-12-17 00:00 UTC, newest first as the store
                // reads them.
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"""
                        {
                            "distinct_id": "8b1e2d44",
                            "event": "sync_switched",
                            "properties": {
                                "$lib": "headfront-traffluent",
                                "enabled": true
                            },
                            "timestamp": "2026-12-18T06:00:00.000Z",
                            "uuid": "1111"
                        }
                        """#.utf8)
                )
                let line = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002")),
                    destination: .axiom,
                    kind: .logLine,
                    sentAt: Date(timeIntervalSince1970: 1_797_570_000),
                    json: Data(#"""
                        {
                            "_time": "2026-12-18T05:00:00.000Z",
                            "level": "error",
                            "message": "A pass failed: <private>",
                            "subsystem": "CloudSync"
                        }
                        """#.utf8)
                )
                let screen = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000003")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_465_600),
                    json: Data(#"{"event":"$screen","properties":{"$screen_name":"Home"}}"#.utf8)
                )
                let store = MockSharingRecordStore()
                given(store).items().willProduce { DeferredTask { [event, line, screen] }.eraseToAnyUnitOfWork() }
                Container.sharingRecordStore.register { store }
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willReturn(nil)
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
                let expectedLines = ["sharedItem-\(line.id.uuidString)"]
                let expectedEvents = ["sharedItem-\(event.id.uuidString)", "sharedItem-\(screen.id.uuidString)"]
                var actualLines: [String] = []
                var actualEvents: [String] = []
                var selected: [String] = []

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "sharedFilterLogLines")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedFilterLogLines").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualLines = try view.findAll(ViewType.Button.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedItem-")) == true }
                            .map { try $0.accessibilityIdentifier() }
                        selected = try view.findAll(ViewType.Button.self) { button in
                            (try? button.accessibilityIdentifier().hasPrefix("sharedFilter")) == true
                                && (try? button.accessibilityTraits().contains(.isSelected)) == true
                        }
                        .map { try $0.accessibilityIdentifier() }
                        try view.find(viewWithAccessibilityIdentifier: "sharedFilterUsageEvents").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualEvents = try view.findAll(ViewType.Button.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedItem-")) == true }
                            .map { try $0.accessibilityIdentifier() }
                    }
                }

                #expect(actualLines == expectedLines)
                #expect(selected == ["sharedFilterLogLines"])
                #expect(actualEvents == expectedEvents)
            }
        }
    }

    @Test func startingANewAnonymousIDShowsTheNewOne() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let event = SharedItem(
                    id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
                    destination: .postHog,
                    kind: .usageEvent,
                    sentAt: Date(timeIntervalSince1970: 1_797_573_600),
                    json: Data(#"""
                        {
                            "distinct_id": "8b1e2d44",
                            "event": "sync_switched",
                            "properties": {
                                "$lib": "headfront-traffluent",
                                "enabled": true
                            },
                            "timestamp": "2026-12-18T06:00:00.000Z",
                            "uuid": "1111"
                        }
                        """#.utf8)
                )
                let store = MockSharingRecordStore()
                given(store).items().willProduce { DeferredTask { [event] }.eraseToAnyUnitOfWork() }
                Container.sharingRecordStore.register { store }
                let current = Mutex<UUID?>(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(true)
                    .anonymousID.willProduce { current.withLock { $0 } }
                    .startNewAnonymousID().willProduce { current.withLock { $0 = UUID(uuidString: "11111111-2222-4333-8444-555555555555") } }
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
                var before: String?
                var after: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "sharedNewAnonymousID")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        before = try view.find(viewWithAccessibilityIdentifier: "sharedAnonymousID").text().string()
                        try view.find(viewWithAccessibilityIdentifier: "sharedNewAnonymousID").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        after = try view.find(viewWithAccessibilityIdentifier: "sharedAnonymousID").find(ViewType.Text.self).string()
                    }
                }

                #expect(before == "8b1e2d44-5f3a-4c6b-9d7e-0a1b2c3d4e5f")
                #expect(after == "11111111-2222-4333-8444-555555555555")
                verify(analytics).startNewAnonymousID().called(.once)
            }
        }
    }
}
