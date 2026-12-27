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

// What VoiceOver says once the person answers a question the Data and permissions page asked: the very
// words its section shows, once, and nothing for what the page reads as it opens. The announcement is
// made in the same turn of the main actor as the words, so a test waits for the words alone.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewAskAnnouncementTests {
    @Test(arguments: [
        (CalendarAccess.allowed, "Headfront uses how busy each day of your calendar is."),
        (.refused, "Calendar access is off. You can turn it on in the Settings app, under Headfront."),
        (.restricted, "Calendar access is turned off by a restriction on this iPhone, such as Screen Time.")
    ])
    func askingForTheCalendarAnnouncesTheAnswerInTheWordsShown(answer: CalendarAccess, expectedWords: String) async throws {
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
                given(calendarService)
                    .access.willReturn(.notDetermined)
                    .requestAccess().willProduce { DeferredTask { answer }.eraseToAnyUnitOfWork() }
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
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    verify(announcements).announce(.any).called(.never)
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Use your calendar").tap()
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
        (
            HealthServiceError?.none,
            "Headfront uses the Health data you share. Health decides which kinds you share; change them in the Health app."
        ),
        (.cannotAuthorize, "Health couldn't ask just now. Try again."),
        (.unavailable, "This device keeps no Health data.")
    ])
    func askingForTheHealthDataAnnouncesWhatTheSectionSays(failure: HealthServiceError?, expectedWords: String) async throws {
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
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                    .requestFeatureAuthorization().willProduce {
                        DeferredTask { () throws in if let failure { throw failure } }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let button = try view.find(button: "Use your Health data for predictions")
                            guard button.isDisabled() == false else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    verify(announcements).announce(.any).called(.never)
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Use your Health data for predictions").tap()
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

    // HealthKit doesn't say what the person picked, so the section reads it once they answered, through the
    // same call it makes as the page opens, which announces nothing.
    @Test(arguments: [
        (HealthServiceError?.none, "Headfront reads the doses of 2 medications you share."),
        (
            .cannotAuthorize,
            """
            Health couldn't show its list just now. Try again. \
            To change which Headfront reads, open Medications in the Health app, pick one, then tap Data Sources & Access.
            """
        ),
        (.unavailable, "This device keeps no Health data.")
    ])
    func askingForTheMedicationsAnnouncesHowManyAreSharedOrTheFailure(failure: HealthServiceError?, expectedWords: String) async throws {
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
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let asked = Mutex(false)
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce {
                        DeferredTask { asked.withLock { $0 } ? MedicationAccess.shared(count: 2) : .noneShared }.eraseToAnyUnitOfWork()
                    }
                    .requestMedicationAuthorization().willProduce {
                        DeferredTask { () throws in
                            if let failure { throw failure }
                            asked.withLock { $0 = true }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let button = try view.find(button: "Use your medications for predictions")
                            guard button.isDisabled() == false else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    verify(announcements).announce(.any).called(.never)
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Use your medications for predictions").tap()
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

    // The section shows only its button then, so there are no words to say.
    // Asked for the first time, then to change which of two are shared: none either way, said where the
    // section says how many until the person leaves the page, and never as the page opens.
    @Test(arguments: [
        (MedicationAccess.noneShared, "useMedications"),
        (.shared(count: 2), "changeMedications")
    ])
    func sharingNoMedicationWhenAskedSaysSoUntilThePersonLeavesThePage(before: MedicationAccess, button: String) async throws {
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
                let clock = TestClock()
                Container.settingsClock.register { AnyClock(clock) }
                Container.settingsURLOpener.register { urlOpener }
                let deviceSync = MockDeviceSync()
                given(deviceSync)
                    .status.willReturn(.syncing)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let asked = Mutex(false)
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce {
                        DeferredTask { asked.withLock { $0 } ? MedicationAccess.noneShared : before }.eraseToAnyUnitOfWork()
                    }
                    // The person takes five seconds over HealthKit's sheet, which it shows.
                    .requestMedicationAuthorization().willProduce {
                        DeferredTask {
                            await clock.advance(by: .seconds(5))
                            asked.withLock { $0 = true }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                let expectedWords = "No medications shared."
                var shownAsThePageOpened = true
                var buttonDisabled: Bool?
                var shownOnceBack = true
                var buttonShownOnceBack: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let button = try view.find(viewWithAccessibilityIdentifier: button).button()
                            guard button.isDisabled() == false else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        shownAsThePageOpened = (try? view.find(text: expectedWords)) != nil
                        try view.find(viewWithAccessibilityIdentifier: button).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        buttonDisabled = try view.find(viewWithAccessibilityIdentifier: "useMedications").button().isDisabled()
                        // The back button is the navigation stack's own, which ViewInspector can't tap.
                        try view.find(ViewType.NavigationStack.self).scrollView(0).navigationDestination().set(isPresented: false)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        shownOnceBack = (try? view.find(text: expectedWords)) != nil
                        buttonShownOnceBack = (try? view.find(viewWithAccessibilityIdentifier: "useMedications")) != nil
                    }
                }

                #expect(!shownAsThePageOpened)
                #expect(buttonDisabled == false)
                #expect(!shownOnceBack)
                #expect(buttonShownOnceBack == true)
                verify(healthService).requestMedicationAuthorization().called(.once)
                verify(announcements)
                    .announce(.value(expectedWords)).called(.once)
                    .announce(.any).called(.once)
            }
        }
    }

    @Test(arguments: [
        (
            CalendarAccess.allowed, HealthFeatureAccess.requested, MedicationAccess.shared(count: 1),
            [
                "Headfront uses how busy each day of your calendar is.",
                "Headfront uses the Health data you share. Health decides which kinds you share; change them in the Health app.",
                "Headfront reads the doses of 1 medication you share."
            ]
        ),
        (
            .refused, .unavailable, .unavailable,
            [
                "Calendar access is off. You can turn it on in the Settings app, under Headfront.",
                "This device keeps no Health data."
            ]
        ),
        (
            .restricted, .notRequested, .noneShared,
            ["Calendar access is turned off by a restriction on this iPhone, such as Screen Time."]
        )
    ])
    func openingThePageAnnouncesNoneOfTheAnswersGivenBefore(
        calendar: CalendarAccess,
        health: HealthFeatureAccess,
        medications: MedicationAccess,
        expectedWords: [String]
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
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { health }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { medications }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in for words in expectedWords { _ = try view.find(text: words) } }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(announcements).announce(.any).called(.never)
            }
        }
    }

    // Asking turns a switch the person had turned off back on, so the words are those of a source in use.
    @Test(arguments: [
        (DataUseSwitched.Source.calendar, "useCalendar", "Headfront uses how busy each day of your calendar is."),
        (
            .health, "useHealth",
            "Headfront uses the Health data you share. Health decides which kinds you share; change them in the Health app."
        ),
        (.medications, "useMedications", "Headfront reads the doses of 2 medications you share.")
    ])
    func askingWithTheSwitchOffAnnouncesThatTheSourceIsInUse(
        source: DataUseSwitched.Source, button: String, expectedWords: String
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
                given(calendarService)
                    .access.willReturn(.notDetermined)
                    .requestAccess().willProduce { DeferredTask { CalendarAccess.allowed }.eraseToAnyUnitOfWork() }
                Container.calendarService.register { calendarService }
                let calendarUse = MockCalendarUsePreference()
                given(calendarUse)
                    .isOn.willReturn(source != .calendar)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.calendarUsePreference.register { calendarUse }
                let healthUse = MockHealthUsePreference()
                given(healthUse)
                    .isOn.willReturn(source != .health)
                    .updates().willProduce { AsyncStream { _ in } }
                    .turnOn().willReturn()
                    .turnOff().willReturn()
                Container.healthUsePreference.register { healthUse }
                let medicationUse = MockMedicationUsePreference()
                given(medicationUse)
                    .isOn.willReturn(source != .medications)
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
                let asked = Mutex(false)
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .requestFeatureAuthorization().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce {
                        DeferredTask { asked.withLock { $0 } ? MedicationAccess.shared(count: 2) : .noneShared }.eraseToAnyUnitOfWork()
                    }
                    .requestMedicationAuthorization().willProduce { DeferredTask { asked.withLock { $0 = true } }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let button = try view.find(viewWithAccessibilityIdentifier: button).button()
                            guard button.isDisabled() == false else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: button).button().tap()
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

    // The person leaves the settings for the sources with the system's question up, and answers it from
    // there: an answer that comes after the wait for it was cancelled says nothing and moves nothing, so
    // coming back asks again.
    @Test func leavingTheSettingsBeforeAnsweringAnnouncesNothing() async throws {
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
                let questions = Mutex(0)
                let answer = SingleValueSubject<CalendarAccess>()
                let left = SingleValueSubject<Void>()
                let calendarService = MockCalendarService()
                given(calendarService)
                    .access.willReturn(.notDetermined)
                    .requestAccess().willProduce {
                        let question = questions.withLock { questions in
                            questions += 1
                            return questions
                        }
                        guard question == 1 else {
                            return DeferredTask { try await SingleValueSubject<CalendarAccess>().execute() }.eraseToAnyUnitOfWork()
                        }
                        // The answer is waited for in a task of its own, so the question outlasts being
                        // cancelled, as the system's does.
                        return DeferredTask {
                            try await withTaskCancellationHandler {
                                try await Task { try await answer.execute() }.value
                            } onCancel: {
                                try? left.send()
                            }
                        }.eraseToAnyUnitOfWork()
                    }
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
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Use your calendar").tap()
                    }
                    try await wait(until: questions.withLock { $0 } == 1, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAbout").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Sources").tap()
                    }
                    // Sent as the settings' wait is cancelled, so the answer below comes after they went away.
                    try await left.execute()
                    try answer.send(.allowed)
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Back").tap()
                    }
                    // Asked only once the step, still asking, starts its wait over: the first wait resumed when the
                    // answer was sent, before the settings showed again.
                    try await wait(until: questions.withLock { $0 } == 2, timeout: .seconds(5))
                }

                verify(announcements).announce(.any).called(.never)
            }
        }
    }
}
