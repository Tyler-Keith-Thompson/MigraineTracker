import Afluent
import Announcements
import CalendarService
import Clocks
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import HealthService
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Mockable
import OptionalFeatures
import PressureUnits
import SharingRecord
import SwiftUI
import Testing
import UsageAnalytics
import ViewInspector
@testable import SettingsFeature

// The list: a row a page, each saying where its setting stands, each pushing its page. Health's and
// the medications' checks run on the screen as it shows, so the rows that say what they found are
// read until they do; each read is one inspection, and the suite's time limit ends a wait that
// never would.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewListTests {
    @Test func eachRowSaysWhereItsSettingStandsBeforeThePersonChangesAnything() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(false)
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
                let expected: [String: String] = [
                    "settingsUnits": "inHg · °F",
                    "settingsMainKind": "Migraine",
                    "settingsData": "Off",
                    "settingsNotifications": "Off",
                    "settingsSync": "On",
                    "settingsAnalytics": "Off",
                    "settingsNewFeatures": "Off"
                ]
                var actual: [String: String] = [:]
                var aboutValues: Int?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        for identifier in expected.keys.sorted() {
                            actual[identifier] = try view.find(viewWithAccessibilityIdentifier: "\(identifier)Value")
                                .find(ViewType.Text.self).string()
                        }
                        aboutValues = try view.find(viewWithAccessibilityIdentifier: "settingsAbout").findAll(ViewType.Text.self).count
                    }
                }

                #expect(actual == expected)
                #expect(aboutValues == 1)
            }
        }
    }

    @Test func eachRowSaysWhereItsSettingStandsOnceThePersonChangedIt() async throws {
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
                given(matchNotification).isOn.willReturn(true)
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
                given(mainKind).kind.willReturn(.jointPain(.knees))
                Container.mainPainKindPreference.register { mainKind }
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
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expected: [String: String] = [
                    "settingsUnits": "hPa · °C",
                    "settingsMainKind": PainKind.jointPain(.knees).title,
                    "settingsData": "Calendar, Health and Medications on",
                    "settingsNotifications": "On",
                    "settingsSync": "Off",
                    "settingsAnalytics": "On",
                    "settingsNewFeatures": "Off"
                ]
                var actual: [String: String] = [:]

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    while (try? await sut.inspection.inspect { view in
                        _ = try view.find(text: "Calendar, Health and Medications on")
                    }) == nil {
                        await Task.yield()
                    }
                    try await sut.inspection.inspect { view in
                        for identifier in expected.keys.sorted() {
                            actual[identifier] = try view.find(viewWithAccessibilityIdentifier: "\(identifier)Value")
                                .find(ViewType.Text.self).string()
                        }
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    // Each answer Health and the calendar can give, the rest left as the person hasn't been asked.
    @Test(arguments: [
        (CalendarAccess.notDetermined, HealthFeatureAccess.notRequested, MedicationAccess.noneShared, "Off"),
        (.refused, .unavailable, .unavailable, "Off"),
        (.notDetermined, .requested, .noneShared, "Health on"),
        (.allowed, .notRequested, .noneShared, "Calendar on"),
        (.notDetermined, .notRequested, .shared(count: 1), "Medications on"),
        (.allowed, .requested, .noneShared, "Calendar and Health on")
    ])
    func theDataRowNamesWhatThePersonLetsHeadfrontRead(
        calendar: CalendarAccess,
        health: HealthFeatureAccess,
        medications: MedicationAccess,
        expected: String
    ) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(false)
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
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(calendar)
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
                given(healthService).featureAccess().willProduce { DeferredTask { health }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { medications }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                var actual: String?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    // Health's checks answer as the screen shows; the row says so once they have.
                    while actual != expected {
                        try await sut.inspection.inspect { view in
                            actual = try view.find(viewWithAccessibilityIdentifier: "settingsDataValue").find(ViewType.Text.self).string()
                        }
                        await Task.yield()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test(arguments: [
        (SyncStatus.off, "Off"),
        (.syncing, "On"),
        (.waitingForKey, "Waiting"),
        (.noAccount, "Not syncing"),
        (.notSyncing(.iCloudFull), "Not syncing"),
        (.notSyncing(.offline), "Not syncing")
    ])
    func theSyncRowSaysWhereSyncingStands(status: SyncStatus, expected: String) {
        let step = SyncStep.settled(status)

        let actual = step.value

        #expect(actual == expected)
    }

    @Test func theSyncRowSaysCheckingWhileAPassOrAChangeRuns() {
        let steps = [SyncStep.checking, .changing(enabled: true), .changing(enabled: false)]
        let expected = ["Checking…", "Checking…", "Checking…"]

        let actual = steps.map(\.value)

        #expect(actual == expected)
    }

    // VoiceOver hears each row as a button named by its page, with its value; the units by name, as
    // it would spell a symbol out.
    @Test func eachRowReadsToVoiceOverAsItsPageAndItsValue() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(false)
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
                let expectedLabels = [
                    "Units", "Your main kind of pain", "Data and permissions", "Notifications", "Sync", "Help improve Headfront",
                    "Try new features", "About and sources"
                ]
                let expectedValues = ["Inches of mercury, Fahrenheit", "Migraine", "Off", "Off", "On", "Off", "Off", ""]
                var actualLabels: [String] = []
                var actualValues: [String] = []

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        for page in SettingsPage.allCases {
                            let row = try view.find(viewWithAccessibilityIdentifier: page.identifier).button()
                            actualLabels.append(try row.accessibilityLabel().string())
                            actualValues.append(try row.accessibilityValue().string())
                        }
                    }
                }

                #expect(actualLabels == expectedLabels)
                #expect(actualValues == expectedValues)
            }
        }
    }

    @Test(arguments: SettingsPage.allCases)
    func eachRowPushesItsPageUnderItsTitle(page: SettingsPage) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics)
                    .isGranted.willReturn(false)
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
                // What only that page holds.
                let expectedContent: [SettingsPage: String] = [
                    .units: "Pressure unit",
                    .mainKind: "The large button on Home and on your watch logs it with one tap.",
                    .dataAndPermissions: "Your calendar",
                    .notifications: "Off. No notification goes out.",
                    .sync: "Syncing with your other devices.",
                    .analytics: "Off. Nothing is noted.",
                    .newFeatures: "Off. Home shows the pressure alone, and History one chart at a time.",
                    .about: "Data sources"
                ]
                var headersBefore: Int?
                var headersAfter: Int?
                var contentBefore: Bool?
                var contentAfter: Bool?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        headersBefore = view.findAll(ViewType.Text.self) { try $0.string() == page.title }
                            .filter { (try? $0.accessibilityTraits().contains(.isHeader)) == true }.count
                        contentBefore = (try? view.find(text: expectedContent[page] ?? "")) != nil
                        try view.find(viewWithAccessibilityIdentifier: page.identifier).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        headersAfter = view.findAll(ViewType.Text.self) { try $0.string() == page.title }
                            .filter { (try? $0.accessibilityTraits().contains(.isHeader)) == true }.count
                        contentAfter = (try? view.find(text: expectedContent[page] ?? "")) != nil
                    }
                }

                #expect(headersBefore == 0)
                #expect(contentBefore == false)
                #expect(headersAfter == 1)
                #expect(contentAfter == true)
            }
        }
    }
}
