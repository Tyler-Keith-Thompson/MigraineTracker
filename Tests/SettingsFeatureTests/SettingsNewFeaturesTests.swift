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
import SharingRecord
import SwiftUI
import SwiftUITracking
import Testing
import TrackerTesting
import Trackers
import UsageAnalytics
import ViewInspector
@testable import SettingsFeature

// "Try new features": its row, its page and its switch, over the real preference and defaults of each
// test's own. Sharing is off throughout, so nothing here needs it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsNewFeaturesTests {
    // Off until turned on: the row says so; the page says what these are, and each feature's name,
    // sentence and standing; a tap turns it on, says so there and in the row, and keeps it, so a
    // preference made over the same defaults later, as on the next launch, reads it on; another tap
    // turns it off again. Neither flip is tracked.
    @Test func aFeatureIsOffUntilTurnedOnAndThePickIsKept() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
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
                    let suite = "SettingsNewFeaturesTests.\(UUID().uuidString)"
                    let defaults = try #require(UserDefaults(suiteName: suite))
                    defer { defaults.removePersistentDomain(forName: suite) }
                    Container.optionalFeatureDefaults.register { defaults }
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
                    var actualRows: [String?] = []
                    var actualIntroduction: Bool?
                    var actualNames: [String] = []
                    var actualSummary: Bool?
                    var actualSwitches: [Bool] = []
                    var actualStandings: [String] = []
                    var actualKept: [Set<OptionalFeature>] = []

                    func readRow<V>(_ view: InspectableView<V>) {
                        actualRows.append(
                            try? view.find(viewWithAccessibilityIdentifier: "settingsNewFeaturesValue").find(ViewType.Text.self).string()
                        )
                    }
                    func readSwitch<V>(_ view: InspectableView<V>) throws {
                        actualSwitches.append(try view.find(SwitchRow.self).actualView().isOn)
                        actualStandings.append(
                            try view.find(viewWithAccessibilityIdentifier: "allWeatherChartStatus").find(ViewType.Text.self).string()
                        )
                        // A preference of its own over the same defaults, as the next launch makes.
                        actualKept.append(withTestContainer {
                            Container.optionalFeatureDefaults.register { defaults }
                            Container.optionalFeaturePreference.useProduction()
                            return Container.optionalFeaturePreference().turnedOn
                        })
                    }

                    let sut = SettingsView()
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        try await sut.inspection.inspect { view in
                            readRow(view)
                            try view.find(viewWithAccessibilityIdentifier: "settingsNewFeatures").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            actualIntroduction = (try? view.find(
                                text: "Features we're still working on. Turn one on to try it. They may change or go away."
                            )) != nil
                            actualNames = try view.findAll(SwitchRow.self).map { try $0.actualView().title }
                            actualSummary = (try? view.find(
                                text: "Shows pressure, temperature, humidity and air quality as lines over each other in one chart, "
                                    + "on Home and in History. Your sleep and heart rate variability join them when you share them in Health."
                            )) != nil
                            try readSwitch(view)
                            try view.find(viewWithAccessibilityIdentifier: "allWeatherChartSwitch").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            readRow(view)
                            try readSwitch(view)
                            try view.find(viewWithAccessibilityIdentifier: "allWeatherChartSwitch").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            readRow(view)
                            try readSwitch(view)
                        }
                    }

                    #expect(actualRows == ["Off", "1 on", "Off"])
                    #expect(actualIntroduction == true)
                    #expect(actualNames == ["All weather in one chart"])
                    #expect(actualSummary == true)
                    #expect(actualSwitches == [false, true, false])
                    #expect(actualStandings == [
                        "Off. Home shows the pressure alone, and History one chart at a time.",
                        "On. Home shows it, and History opens on it.",
                        "Off. Home shows the pressure alone, and History one chart at a time."
                    ])
                    #expect(actualKept == [[], [.allWeatherChart], []])
                }
            }

            #expect(tracked.records.isEmpty)
        }
    }

    // On from an earlier launch, the row says so as the settings open, and a change made elsewhere
    // while they show is read there.
    @Test func aPickFromBeforeShowsAndAChangeMadeElsewhereIsRead() async throws {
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
                let suite = "SettingsNewFeaturesTests.\(UUID().uuidString)"
                let defaults = try #require(UserDefaults(suiteName: suite))
                defer { defaults.removePersistentDomain(forName: suite) }
                Container.optionalFeatureDefaults.register { defaults }
                Container.optionalFeaturePreference.useProduction()
                Container.optionalFeaturePreference().turnOn(.allWeatherChart)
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
                var actualBefore: String?
                var actualAfter: String?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        actualBefore = try view.find(viewWithAccessibilityIdentifier: "settingsNewFeaturesValue").find(ViewType.Text.self).string()
                    }
                    Container.optionalFeaturePreference().turnOff(.allWeatherChart)
                    // The row follows once the change reaches the screen's task; the time limit ends a
                    // wait that never would.
                    while actualAfter != "Off" {
                        try await sut.inspection.inspect { view in
                            actualAfter = try view.find(viewWithAccessibilityIdentifier: "settingsNewFeaturesValue")
                                .find(ViewType.Text.self).string()
                        }
                        await Task.yield()
                    }
                }

                #expect(actualBefore == "1 on")
                #expect(actualAfter == "Off")
            }
        }
    }

    // It comes right before About, the list's last row.
    @Test func itsRowComesRightBeforeAbout() {
        let expected: [SettingsPage] = [
            .units, .mainKind, .dataAndPermissions, .notifications, .sync, .analytics, .newFeatures, .about
        ]

        #expect(SettingsPage.allCases == expected)
        #expect(SettingsPage.newFeatures.title == "Try new features")
    }
}
