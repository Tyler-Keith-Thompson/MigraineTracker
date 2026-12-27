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
import UniformTypeIdentifiers
import UsageAnalytics
import ViewInspector
@testable import PressureUnits
@testable import SettingsFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The record of what Headfront shared holding every kind of item, pushed from the "Help improve
// Headfront" page over a mocked record store and analytics client: the performance data and the
// feature flag checks beside the usage events and log lines, in the list, its chips, each detail
// and the export. The record is read as each page shows, so each test waits for what the read shows
// before acting on it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewSharingRecordKindsTests {
    /// One item of each kind, newest first, as the store reads them: 2026-12-18 06:00, 05:00, 04:00
    /// and 03:00 UTC.
    static func everyKind() throws -> [SharedItem] {
        let event = SharedItem(
            id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001")),
            destination: .postHog,
            kind: .usageEvent,
            sentAt: Date(timeIntervalSince1970: 1_797_573_600),
            json: Data(#"{"event":"$screen","properties":{"$screen_name":"Home"}}"#.utf8)
        )
        let line = SharedItem(
            id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002")),
            destination: .axiom,
            kind: .logLine,
            sentAt: Date(timeIntervalSince1970: 1_797_570_000),
            json: Data(#"{"level":"error","message":"A pass failed: <private>"}"#.utf8)
        )
        let traces = SharedItem(
            id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000003")),
            destination: .axiom,
            kind: .performanceData,
            sentAt: Date(timeIntervalSince1970: 1_797_566_400),
            json: Data(#"""
                {
                    "resource": {"app.version": "1.0 (42)", "device.family": "iPhone", "os.version": "iOS 26.2", "service.name": "Headfront"},
                    "scope": "Headfront",
                    "spans": [{
                        "attributes": {"stage": "Filling the weather"},
                        "end": "2026-12-18T03:59:00.300000000Z",
                        "kind": "internal",
                        "name": "Filling the weather",
                        "spanId": "1112131415161718",
                        "start": "2026-12-18T03:59:00.000000000Z",
                        "status": "ok",
                        "traceId": "0102030405060708090a0b0c0d0e0f10"
                    }]
                }
                """#.utf8)
        )
        let flags = SharedItem(
            id: try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000004")),
            destination: .postHog,
            kind: .flagCheck,
            sentAt: Date(timeIntervalSince1970: 1_797_562_800),
            json: Data(#"{"api_key":"phc_test","distinct_id":"8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F","geoip_disable":true}"#.utf8)
        )
        return [event, line, traces, flags]
    }

    @Test func theListShowsEveryKindWithAChipForEachAndTheExportHoldsThemAll() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let items = try Self.everyKind()
                let store = MockSharingRecordStore()
                given(store).items().willProduce { DeferredTask { items }.eraseToAnyUnitOfWork() }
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
                let locale = Locale(identifier: "en_US")
                let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: locale.calendar, timeZone: .current)
                let expectedRows = [
                    "Opened a screen, \(items[0].sentAt.formatted(time)), to PostHog",
                    "An error Headfront logged, \(items[1].sentAt.formatted(time)), to Axiom",
                    "How long 1 piece of Headfront's work took, \(items[2].sentAt.formatted(time)), to Axiom",
                    "Checked which features are on, \(items[3].sentAt.formatted(time)), to PostHog"
                ]
                let expectedHints = [
                    "Shows exactly what was sent.", "Shows exactly what was sent.", "Shows the values that were sent.", "Shows exactly what was sent."
                ]
                let expectedChips = [
                    "sharedFilterEverything", "sharedFilterUsageEvents", "sharedFilterLogLines",
                    "sharedFilterPerformanceData", "sharedFilterFlagChecks"
                ]
                let expectedKinds = ["usageEvent", "logLine", "performanceData", "flagCheck"]
                var actualRows: [String] = []
                var actualHints: [String] = []
                var actualChips: [String] = []
                var actualChipTitles: [String] = []
                var performanceOnly: [String] = []
                var flagChecksOnly: [String] = []
                var exported: [SharedItem] = []

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, locale)) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "sharedFilterPerformanceData")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let rows = view.findAll(ViewType.Button.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedItem-")) == true }
                        actualRows = try rows.map { try $0.accessibilityLabel().string() }
                        actualHints = try rows.map { try $0.accessibilityHint().string() }
                        let chips = view.findAll(ViewType.Button.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedFilter")) == true }
                        actualChips = try chips.map { try $0.accessibilityIdentifier() }
                        actualChipTitles = try chips.map { try $0.labelView().text().string() }
                        exported = try view.find(SharingRecordActions.self).actualView().items
                        try view.find(viewWithAccessibilityIdentifier: "sharedFilterPerformanceData").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        performanceOnly = try view
                            .findAll(ViewType.Button.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedItem-")) == true }
                            .map { try $0.accessibilityIdentifier() }
                        try view.find(viewWithAccessibilityIdentifier: "sharedFilterFlagChecks").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        flagChecksOnly = try view
                            .findAll(ViewType.Button.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedItem-")) == true }
                            .map { try $0.accessibilityIdentifier() }
                    }
                }
                let exportedJSON = try await SharingRecordExportFile(items: exported).exported(as: .json)
                let document = try JSONSerialization.jsonObject(with: exportedJSON) as? [String: Any]
                let actualKinds = (document?["items"] as? [[String: Any]])?.compactMap { $0["kind"] as? String }
                let performanceExport = (document?["items"] as? [[String: Any]])?.first { $0["kind"] as? String == "performanceData" }

                #expect(actualRows == expectedRows)
                #expect(actualHints == expectedHints)
                #expect(actualChips == expectedChips)
                #expect(actualChipTitles == ["Everything", "Usage events", "What went wrong", "Performance data", "Feature flag checks"])
                #expect(performanceOnly == ["sharedItem-\(items[2].id.uuidString)"])
                #expect(flagChecksOnly == ["sharedItem-\(items[3].id.uuidString)"])
                #expect(actualKinds == expectedKinds)
                #expect(performanceExport?["sentAs"] as? String == "OTLP protobuf")
                #expect(performanceExport?["sentValues"] != nil)
            }
        }
    }

    // Two kinds, the chips offer only those two beside Everything.
    @Test func theChipsOfferOnlyTheKindsSent() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let all = try Self.everyKind()
                let items = [all[2], all[3]]
                let store = MockSharingRecordStore()
                given(store).items().willProduce { DeferredTask { items }.eraseToAnyUnitOfWork() }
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
                let expected = ["sharedFilterEverything", "sharedFilterPerformanceData", "sharedFilterFlagChecks"]
                var actual: [String] = []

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "sharedFilterEverything")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.findAll(ViewType.Button.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedFilter")) == true }
                            .map { try $0.accessibilityIdentifier() }
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func performanceDataShowsItsValuesByPathAndSaysTheyArentTheBytesSentWhileAFlagCheckShowsWhatWasSent() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let items = try Self.everyKind()
                let store = MockSharingRecordStore()
                given(store).items().willProduce { DeferredTask { items }.eraseToAnyUnitOfWork() }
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
                let expectedPerformanceFields = [
                    "resource.service.name", "resource.app.version", "resource.os.version", "resource.device.family", "scope",
                    "spans[1].name", "spans[1].traceId", "spans[1].spanId", "spans[1].kind", "spans[1].start", "spans[1].end",
                    "spans[1].status", "spans[1].attributes.stage"
                ]
                let expectedFlagFields = ["distinct_id", "api_key", "geoip_disable"]
                var performanceFields: [String] = []
                var performanceName: [String] = []
                var performanceNote: String?
                var performanceDisclosure: String?
                var performanceRaw: String?
                var flagFields: [String] = []
                var flagNote = true
                var flagDisclosure: String?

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "sharedItem-\(items[2].id.uuidString)")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedItem-\(items[2].id.uuidString)").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        let fields = view.findAll(ViewType.VStack.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedField-")) == true }
                        performanceFields = try fields.map { String(try $0.accessibilityIdentifier().dropFirst("sharedField-".count)) }
                        performanceName = try view.find(viewWithAccessibilityIdentifier: "sharedField-spans[1].name")
                            .findAll(ViewType.Text.self).map { try $0.string() }
                        performanceNote = try view.find(viewWithAccessibilityIdentifier: "sharedItemNotAsSent").find(ViewType.Text.self).string()
                        performanceDisclosure = try view.find(viewWithAccessibilityIdentifier: "sharedRawJSON")
                            .find(text: "Show the values sent as JSON").string()
                        try view.find(viewWithAccessibilityIdentifier: "sharedRawJSON").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        performanceRaw = try view.find(viewWithAccessibilityIdentifier: "sharedRawJSONText").text().string()
                    }
                }
                // The flag check's page, from a screen of its own.
                let flagScreen = SettingsView()
                let flagInspection = flagScreen.inspection
                try await ViewHosting.host(flagScreen) {
                    try await flagScreen.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAnalytics").button().tap()
                    }
                    try await flagScreen.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedRecordRow").button().tap()
                    }
                    try await wait(
                        until: (try? await flagInspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "sharedItem-\(items[3].id.uuidString)")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await flagScreen.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "sharedItem-\(items[3].id.uuidString)").button().tap()
                    }
                    try await flagScreen.inspection.inspect { view in
                        let fields = view.findAll(ViewType.VStack.self) { (try? $0.accessibilityIdentifier().hasPrefix("sharedField-")) == true }
                        flagFields = try fields.map { String(try $0.accessibilityIdentifier().dropFirst("sharedField-".count)) }
                        flagNote = (try? view.find(viewWithAccessibilityIdentifier: "sharedItemNotAsSent")) != nil
                        flagDisclosure = try? view.find(viewWithAccessibilityIdentifier: "sharedRawJSON")
                            .find(text: "Show exactly what was sent").string()
                    }
                }

                #expect(performanceFields == expectedPerformanceFields)
                #expect(performanceName == ["spans[1].name", "Filling the weather", "The piece of work Headfront timed, by its name in the app."])
                #expect(performanceNote == SharingRecordWords.notAsSent)
                #expect(performanceDisclosure == "Show the values sent as JSON")
                #expect(performanceRaw == items[2].prettyJSON)
                #expect(flagFields == expectedFlagFields)
                #expect(flagNote == false)
                #expect(flagDisclosure == "Show exactly what was sent")
            }
        }
    }
}
