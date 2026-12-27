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
import URLMacro
import ViewInspector
@testable import PressureUnits
@testable import SettingsFeature

/// What the medication section shows when HealthKit is done asking without its list, and while it asks.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewMedicationListTests {
    // HealthKit returns at once, without its list and without throwing, once the person has decided
    // on every medication in Health.
    @Test(arguments: [
        (MedicationAccess.noneShared, "Use your medications for predictions", String?.none),
        (.shared(count: 2), "Change which medications", "Headfront reads the doses of 2 medications you share.")
    ])
    func anAnswerTooSoonForAPersonSaysTheListDidNotShowAndOpensHealth(
        access: MedicationAccess, title: String, sharedWords: String?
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
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { access }.eraseToAnyUnitOfWork() }
                    .requestMedicationAuthorization().willProduce {
                        DeferredTask { await clock.advance(by: .milliseconds(4)) }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                given(urlOpener).open(.any).willReturn()
                let opened = Mutex(false)
                when(urlOpener).open(.value(#URL("x-apple-health://"))).perform { opened.withLock { $0 = true } }
                let words = """
                    Health didn't show its list, as it asks about each medication only once. \
                    To change which Headfront reads, open Medications in the Health app, pick one, then tap Data Sources & Access.
                    """
                var askDisabled: Bool?
                var sharedWordsShown: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let button = try view.find(button: title)
                            guard button.isDisabled() == false else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: title).tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "medicationsOpenHealth").button().tap()
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        askDisabled = try view.find(button: title).isDisabled()
                        sharedWordsShown = sharedWords.map { (try? view.find(text: $0)) != nil }
                    }
                    try await wait(until: opened.withLock { $0 }, timeout: .seconds(5))
                }

                #expect(askDisabled == false)
                #expect(sharedWordsShown != false)
                verify(announcements)
                    .announce(.value(words)).called(.once)
                    .announce(.any).called(.once)
            }
        }
    }

    @Test func anAnswerAPersonHadTimeToGiveSaysOnlyHowManyAreShared() async throws {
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
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                    .requestMedicationAuthorization().willProduce {
                        DeferredTask { await clock.advance(by: .seconds(5)) }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                let words = "Headfront reads the doses of 2 medications you share."
                let announced = Mutex(false)
                when(announcements).announce(.value(words)).perform { announced.withLock { $0 = true } }
                var notShown: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let button = try view.find(button: "Change which medications")
                            guard button.isDisabled() == false else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Change which medications").tap()
                    }
                    try await wait(until: announced.withLock { $0 }, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        notShown = (try? view.find(viewWithAccessibilityIdentifier: "medicationsNotShown")) != nil
                    }
                }

                #expect(notShown == false)
                verify(announcements).announce(.any).called(.once)
            }
        }
    }

    @Test func askingThatHealthCannotDoKeepsTheSwitchAndSaysWhereToChange() async throws {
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
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                    .requestMedicationAuthorization().willProduce {
                        DeferredTask { () throws in throw HealthServiceError.cannotAuthorize }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                let words = """
                    Health couldn't show its list just now. Try again. \
                    To change which Headfront reads, open Medications in the Health app, pick one, then tap Data Sources & Access.
                    """
                var switchShown: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let button = try view.find(button: "Change which medications")
                            guard button.isDisabled() == false else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Change which medications").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        switchShown = (try? view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")) != nil
                    }
                }

                #expect(switchShown == true)
                verify(announcements)
                    .announce(.value(words)).called(.once)
                    .announce(.any).called(.once)
            }
        }
    }

    // Swapping the controls for others and back reads as a flash.
    @Test func whileHealthIsAskedTheControlsStayAndTheirButtonIsOff() async throws {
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
                let answer = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                    .requestMedicationAuthorization().willProduce {
                        DeferredTask { try await answer.execute() }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                var switchShown: Bool?
                var sharedWordsShown: Bool?
                var firstAskShown: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let button = try view.find(button: "Change which medications")
                            guard button.isDisabled() == false else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Change which medications").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try view.find(button: "Change which medications").isDisabled() else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        switchShown = (try? view.find(viewWithAccessibilityIdentifier: "medicationsUseSwitch")) != nil
                        sharedWordsShown = (try? view.find(text: "Headfront reads the doses of 2 medications you share.")) != nil
                        firstAskShown = (try? view.find(viewWithAccessibilityIdentifier: "useMedications")) != nil
                    }
                }

                #expect(switchShown == true)
                #expect(sharedWordsShown == true)
                #expect(firstAskShown == false)
                verify(announcements).announce(.any).called(.never)
            }
        }
    }
}
