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
import SwiftUITracking
import Testing
import TrackerTesting
import UIKit
import UsageAnalytics
import ViewInspector
@testable import PressureUnits
@testable import SettingsFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The app's own switches for the calendar, the Health data and the medications, against mocked
// preferences, services and URL opener: each shows once its access is granted, flips its preference
// and is tracked through a recording tracker the test sets in the environment, turns back on
// without asking, and says where to remove the access for good, with the button that opens there.
// A wait polls the inspection until Health's checks have answered, as they run in the view's task.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewDataUseTests {
    @Test func onceEachAccessIsGrantedItsSwitchShowsOnWithARemoveAccessLinkInPlaceOfItsButton() async throws {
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
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.calendarUsePreference.register { calendarUse }
                let healthUse = MockHealthUsePreference()
                given(healthUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.healthUsePreference.register { healthUse }
                let medicationUse = MockMedicationUsePreference()
                given(medicationUse)
                    .isOn.willReturn(true)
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
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedValues = ["On", "On", "On"]
                var actualValues: [String] = []
                var linksShown: Bool?
                var buttonsGone: Bool?
                var removalWordsGone: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    // Health's checks answer as the page shows; each switch shows once its check has.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                            _ = try view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        for identifier in ["calendarUseSwitch", "healthUseSwitch", "medicationsUseSwitch"] {
                            actualValues.append(try view.find(viewWithAccessibilityIdentifier: identifier).button().accessibilityValue().string())
                        }
                        linksShown = ["calendarRemoveAccess", "healthRemoveAccess", "medicationsRemoveAccess"].allSatisfy { identifier in
                            (try? view.find(viewWithAccessibilityIdentifier: identifier)) != nil
                        }
                        buttonsGone = ["useCalendar", "useHealth"].allSatisfy { identifier in
                            (try? view.find(viewWithAccessibilityIdentifier: identifier)) == nil
                        }
                        removalWordsGone = ["calendarRemoval", "healthRemoval", "medicationsRemoval"].allSatisfy { identifier in
                            (try? view.find(viewWithAccessibilityIdentifier: identifier)) == nil
                        }
                    }
                }

                #expect(actualValues == expectedValues)
                #expect(linksShown == true)
                #expect(buttonsGone == true)
                #expect(removalWordsGone == true)
            }
        }
    }

    @Test(arguments: DataUseSwitched.Source.allCases)
    func turningASwitchOffTurnsItsPreferenceOffSaysWhereToRemoveTheAccessAndIsTracked(source: DataUseSwitched.Source) async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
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
                        .turnOn().willReturn()
                        .turnOff().willReturn()
                    Container.calendarUsePreference.register { calendarUse }
                    let healthUse = MockHealthUsePreference()
                    given(healthUse)
                        .isOn.willReturn(true)
                        .updates().willProduce { AsyncStream { _ in } }
                        .turnOn().willReturn()
                        .turnOff().willReturn()
                    Container.healthUsePreference.register { healthUse }
                    let medicationUse = MockMedicationUsePreference()
                    given(medicationUse)
                        .isOn.willReturn(true)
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
                    let healthService = MockHealthService()
                    given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                    given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                    Container.healthService.register { healthService }
                    let expectedWords = switch source {
                    case .calendar: "To remove Headfront's access for good, turn off Calendars for Headfront in Settings."
                    case .health:
                        "To remove Headfront's access for good, open the Health app, tap your picture, then Apps, then Headfront."
                    case .medications:
                        """
                        To remove Headfront's access for good, open Medications in the Health app, pick each one, tap Data \
                        Sources & Access, then turn Headfront off.
                        """
                    }
                    var actualValue: String?
                    var actualWords: String?
                    var linkGone: Bool?

                    let sut = SettingsView()
                    let inspection = sut.inspection
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        // Its page, pushed from the list.
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                        }
                        // Health's checks answer as the page shows; each switch shows once its check has.
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                                _ = try view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")
                            }) != nil,
                            timeout: .seconds(5)
                        )
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "\(source.rawValue)UseSwitch").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            actualValue = try view.find(viewWithAccessibilityIdentifier: "\(source.rawValue)UseSwitch")
                                .button().accessibilityValue().string()
                            actualWords = try view.find(viewWithAccessibilityIdentifier: "\(source.rawValue)Removal")
                                .find(ViewType.Text.self).string()
                            linkGone = (try? view.find(viewWithAccessibilityIdentifier: "\(source.rawValue)RemoveAccess")) == nil
                        }
                    }

                    #expect(actualValue == "Off")
                    #expect(actualWords == expectedWords)
                    #expect(linkGone == true)
                    verify(calendarUse).turnOff().called(source == .calendar ? .once : .never)
                    verify(healthUse).turnOff().called(source == .health ? .once : .never)
                    verify(medicationUse).turnOff().called(source == .medications ? .once : .never)
                }
            }
            let expected = [DataUseSwitched(source: source, enabled: false)]

            let actual = tracked.events(of: DataUseSwitched.self)
            #expect(actual == expected)
        }
    }

    // Health and the medications are checked again, which asks nothing, as nothing changed in Health.
    @Test(arguments: DataUseSwitched.Source.allCases)
    func turningASwitchBackOnTurnsItsPreferenceOnWithoutAskingAndIsTracked(source: DataUseSwitched.Source) async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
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
                        .isOn.willReturn(false)
                        .updates().willProduce { AsyncStream { _ in } }
                        .turnOn().willReturn()
                        .turnOff().willReturn()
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
                    let healthService = MockHealthService()
                    given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                    given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                    Container.healthService.register { healthService }
                    var actualValue: String?

                    let sut = SettingsView()
                    let inspection = sut.inspection
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        // Its page, pushed from the list.
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                        }
                        // Health's checks answer as the page shows; each switch shows once its check has.
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                                _ = try view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")
                            }) != nil,
                            timeout: .seconds(5)
                        )
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "\(source.rawValue)UseSwitch").button().tap()
                        }
                        // The check that follows turning Health or the medications back on answers in the view's task.
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                _ = try view.find(viewWithAccessibilityIdentifier: "\(source.rawValue)RemoveAccess")
                            }) != nil,
                            timeout: .seconds(5)
                        )
                        try await sut.inspection.inspect { view in
                            actualValue = try view.find(viewWithAccessibilityIdentifier: "\(source.rawValue)UseSwitch")
                                .button().accessibilityValue().string()
                        }
                    }

                    #expect(actualValue == "On")
                    verify(calendarUse).turnOn().called(source == .calendar ? .once : .never)
                    verify(healthUse).turnOn().called(source == .health ? .once : .never)
                    verify(medicationUse).turnOn().called(source == .medications ? .once : .never)
                    verify(calendarService).requestAccess().called(.never)
                    verify(healthService).requestFeatureAuthorization().called(.never)
                    verify(healthService).requestMedicationAuthorization().called(.never)
                }
            }
            let expected = [DataUseSwitched(source: source, enabled: true)]

            let actual = tracked.events(of: DataUseSwitched.self)
            #expect(actual == expected)
        }
    }

    // HealthKit says it hasn't asked about every kind the sheet holds, as after an update adds one.
    @Test func turningHealthBackOnWhenHealthKitSaysThePersonWasNeverAskedOffersTheButtonAndAsksNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                // Asked before, as the screen shows; never asked, once the switch is turned back on.
                let checks = LockIsolated(0)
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
                    .turnOn().willReturn()
                    .turnOff().willReturn()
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
                    .isOn.willReturn(true)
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
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask {
                                    checks.withValue { count in
                                        count += 1
                                        return count == 1 ? HealthFeatureAccess.requested : .notRequested
                                    }
                                }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                var switchGone: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    // Health's checks answer as the page shows; each switch shows once its check has.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                            _ = try view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "useHealth")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        switchGone = (try? view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")) == nil
                    }
                }

                #expect(switchGone == true)
                verify(healthUse).turnOn().called(.once)
                verify(healthService).requestFeatureAuthorization().called(.never)
            }
        }
    }

    @Test func turningTheCalendarBackOnWhenIOSSaysThePersonWasNeverAskedOffersTheButtonAndAsksNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                // Allowed as the screen shows; forgotten once the switch is turned back on.
                let forgotten = LockIsolated(false)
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
                given(calendarService).access.willProduce { forgotten.value ? CalendarAccess.notDetermined : .allowed }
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
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.healthUsePreference.register { healthUse }
                let medicationUse = MockMedicationUsePreference()
                given(medicationUse)
                    .isOn.willReturn(true)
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
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                var buttonShown: Bool?
                var switchGone: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    // Health's checks answer as the page shows; each switch shows once its check has.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                            _ = try view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    // iOS forgot the answer while the screen showed.
                    forgotten.setValue(true)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "calendarUseSwitch").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        buttonShown = (try? view.find(viewWithAccessibilityIdentifier: "useCalendar")) != nil
                        switchGone = (try? view.find(viewWithAccessibilityIdentifier: "calendarUseSwitch")) == nil
                    }
                }

                #expect(buttonShown == true)
                #expect(switchGone == true)
                verify(calendarUse).turnOn().called(.once)
                verify(calendarService).requestAccess().called(.never)
            }
        }
    }

    @Test func aSwitchTurnedOffElsewhereShowsOff() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let (changes, continuation) = AsyncStream<Bool>.makeStream()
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
                    .updates().willProduce { changes }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.calendarUsePreference.register { calendarUse }
                let healthUse = MockHealthUsePreference()
                given(healthUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.healthUsePreference.register { healthUse }
                let medicationUse = MockMedicationUsePreference()
                given(medicationUse)
                    .isOn.willReturn(true)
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
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                var valueBefore: String?
                var valueAfter: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    // Health's checks answer as the page shows; each switch shows once its check has.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                            _ = try view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        valueBefore = try view.find(viewWithAccessibilityIdentifier: "calendarUseSwitch").button().accessibilityValue().string()
                    }
                    continuation.yield(false)
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "calendarRemoval")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        valueAfter = try view.find(viewWithAccessibilityIdentifier: "calendarUseSwitch").button().accessibilityValue().string()
                    }
                }
                continuation.finish()

                #expect(valueBefore == "On")
                #expect(valueAfter == "Off")
                verify(calendarUse).turnOff().called(.never)
            }
        }
    }

    @Test(arguments: DataUseSwitched.Source.allCases)
    func removeAccessShowsWhereAndItsButtonOpensThatPlace(source: DataUseSwitched.Source) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let opened = SingleValueSubject<URL>()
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
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.calendarUsePreference.register { calendarUse }
                let healthUse = MockHealthUsePreference()
                given(healthUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.healthUsePreference.register { healthUse }
                let medicationUse = MockMedicationUsePreference()
                given(medicationUse)
                    .isOn.willReturn(true)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.medicationUsePreference.register { medicationUse }
                let urlOpener = MockURLOpener()
                given(urlOpener).canOpen(.any).willReturn(true).open(.any).willProduce { url in try? opened.send(url) }
                Container.settingsClock.register { AnyClock(TestClock()) }
                Container.settingsURLOpener.register { urlOpener }
                let deviceSync = MockDeviceSync()
                given(deviceSync)
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let expectedURL = switch source {
                case .calendar: try #require(URL(string: UIApplication.openSettingsURLString))
                case .health, .medications: try #require(URL(string: "x-apple-health://"))
                }
                let expectedTitle = source == .calendar ? "Open Settings" : "Open Health"
                var actualTitle: String?
                var actualURL: URL?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    // Health's checks answer as the page shows; each switch shows once its check has.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                            _ = try view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "\(source.rawValue)RemoveAccess").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        _ = try view.find(viewWithAccessibilityIdentifier: "\(source.rawValue)Removal")
                        let button = try view.find(viewWithAccessibilityIdentifier: "\(source.rawValue)OpenRemoval").button()
                        actualTitle = try button.labelView().text().string()
                        try button.tap()
                    }
                    actualURL = try await opened.execute()
                }

                #expect(actualTitle == expectedTitle)
                #expect(actualURL == expectedURL)
                verify(urlOpener).open(.any).called(.once)
            }
        }
    }

    @Test func whereTheHealthAppCannotBeOpenedItsButtonIsLeftOutAndTheWordsStay() async throws {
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
                    .isOn.willReturn(false)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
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
                given(urlOpener).canOpen(.any).willReturn(false)
                Container.settingsClock.register { AnyClock(TestClock()) }
                Container.settingsURLOpener.register { urlOpener }
                let deviceSync = MockDeviceSync()
                given(deviceSync)
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                var healthWords: Bool?
                var healthButtonGone: Bool?
                var medicationsButtonGone: Bool?
                var settingsButtonShown: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    // Health's checks answer as the page shows; each switch shows once its check has.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                            _ = try view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        healthWords = (try? view.find(viewWithAccessibilityIdentifier: "healthRemoval")) != nil
                        healthButtonGone = (try? view.find(viewWithAccessibilityIdentifier: "healthOpenRemoval")) == nil
                        medicationsButtonGone = (try? view.find(viewWithAccessibilityIdentifier: "medicationsOpenRemoval")) == nil
                        settingsButtonShown = (try? view.find(viewWithAccessibilityIdentifier: "calendarOpenRemoval")) != nil
                    }
                }

                #expect(healthWords == true)
                #expect(healthButtonGone == true)
                #expect(medicationsButtonGone == true)
                #expect(settingsButtonShown == true)
                verify(urlOpener).canOpen(.value(try #require(URL(string: "x-apple-health://")))).called(.once)
            }
        }
    }

    @Test func askingForHealthWithItsSwitchOffTurnsItBackOn() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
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
                        .turnOn().willReturn()
                        .turnOff().willReturn()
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
                        .isOn.willReturn(true)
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
                    let healthService = MockHealthService()
                    given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                                        given(healthService).requestFeatureAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    Container.healthService.register { healthService }
                    var actualValue: String?

                    let sut = SettingsView()
                    let inspection = sut.inspection
                    try await ViewHosting.host(sut.tracker(tracker)) {
                        // Its page, pushed from the list.
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                        }
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                _ = try view.find(viewWithAccessibilityIdentifier: "useHealth").button().tap()
                            }) != nil,
                            timeout: .seconds(5)
                        )
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                _ = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch")
                            }) != nil,
                            timeout: .seconds(5)
                        )
                        try await sut.inspection.inspect { view in
                            actualValue = try view.find(viewWithAccessibilityIdentifier: "healthUseSwitch").button().accessibilityValue().string()
                        }
                    }

                    #expect(actualValue == "On")
                    verify(healthUse).turnOn().called(.once)
                    verify(healthService).requestFeatureAuthorization().called(.once)
                }
            }
            let expected = [DataUseSwitched(source: .health, enabled: true)]

            let actual = tracked.events(of: DataUseSwitched.self)
            #expect(actual == expected)
        }
    }

    @Test(arguments: [
        (true, true, true, "Calendar, Health and Medications on"),
        (false, true, true, "Health and Medications on"),
        (true, false, false, "Calendar on"),
        (false, false, true, "Medications on"),
        (false, false, false, "Off")
    ])
    func theDataRowNamesOnlyWhatIsGrantedAndSwitchedOn(calendarOn: Bool, healthOn: Bool, medicationsOn: Bool, expected: String) async throws {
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
                    .isOn.willReturn(calendarOn)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.calendarUsePreference.register { calendarUse }
                let healthUse = MockHealthUsePreference()
                given(healthUse)
                    .isOn.willReturn(healthOn)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.healthUsePreference.register { healthUse }
                let medicationUse = MockMedicationUsePreference()
                given(medicationUse)
                    .isOn.willReturn(medicationsOn)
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
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                var actual: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Health's checks answer as the screen shows; the row says so once they have.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let value = try view.find(viewWithAccessibilityIdentifier: "settingsDataValue").find(ViewType.Text.self).string()
                            guard value == expected else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "settingsDataValue").find(ViewType.Text.self).string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }
}
