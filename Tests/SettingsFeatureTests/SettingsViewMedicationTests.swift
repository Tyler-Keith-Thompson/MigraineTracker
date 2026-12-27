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
// The medication section against a mocked Health service: which medications the person shares,
// found out as the screen shows, HealthKit's sheet asked for once on a tap, and what shows after. A
// wait polls the inspection until the answer shows, as the work runs in the view's task.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewMedicationTests {
    @Test func aPersonSharingNoMedicationSeesWhatIsReadAndTheButtonAndNothingIsAsked() async throws {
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
                let expectedWhy = "Headfront can learn whether the doses you log in the Health app come before your pain. "
                    + "You pick which medications it reads, and it keeps nothing."
                var actualWhy: String?
                var actualWords: Bool?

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
                    try await sut.inspection.inspect { view in
                        actualWhy = try view.find(text: expectedWhy).string()
                        actualWords = (try? view.find(viewWithAccessibilityIdentifier: "medicationsAnswer")) != nil
                    }
                }

                #expect(actualWhy == expectedWhy)
                #expect(actualWords == false)
                verify(healthService).medicationAccess().called(.once)
                verify(healthService).requestMedicationAuthorization().called(.never)
            }
        }
    }

    // Until Health says what the person shares, the button can't ask.
    @Test func whileTheSectionFindsOutWhatThePersonSharesTheButtonIsOff() async throws {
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
                let checking = SingleValueSubject<Void>()
                let answer = SingleValueSubject<MedicationAccess>()
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce {
                        DeferredTask {
                            try? checking.send()
                            return try await answer.execute()
                        }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                var disabledWhileChecking: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await checking.execute()
                    try await sut.inspection.inspect { view in
                        disabledWhileChecking = try view.find(button: "Use your medications for predictions").isDisabled()
                    }
                    try answer.send(.noneShared)
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let button = try view.find(button: "Use your medications for predictions")
                            guard button.isDisabled() == false else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }

                #expect(disabledWhileChecking == true)
                verify(healthService).requestMedicationAuthorization().called(.never)
            }
        }
    }

    @Test func aPersonSharingTwoMedicationsSeesHowManyAndAButtonToChangeWhich() async throws {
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
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 2) }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let words = "Headfront reads the doses of 2 medications you share."
                var changeOffered: Bool?
                var useGone: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        changeOffered = (try? view.find(button: "Change which medications")) != nil
                        useGone = (try? view.find(viewWithAccessibilityIdentifier: "useMedications")) == nil
                    }
                }

                #expect(changeOffered == true)
                #expect(useGone == true)
                verify(healthService).requestMedicationAuthorization().called(.never)
            }
        }
    }

    // HealthKit doesn't say what the person picked, so the section checks again after the sheet.
    @Test func tappingTheButtonAsksOnceAndThenSaysHowManyMedicationsAreShared() async throws {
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
                        DeferredTask { asked.withLock { $0 } ? MedicationAccess.shared(count: 1) : .noneShared }.eraseToAnyUnitOfWork()
                    }
                    .requestMedicationAuthorization().willProduce {
                        DeferredTask { asked.withLock { $0 = true } }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                let words = "Headfront reads the doses of 1 medication you share."
                var changeOffered: Bool?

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
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Use your medications for predictions").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        changeOffered = (try? view.find(button: "Change which medications")) != nil
                    }
                }

                #expect(changeOffered == true)
                verify(healthService).requestMedicationAuthorization().called(.once)
                verify(healthService).medicationAccess().called(.exactly(2))
                verify(healthService).requestFeatureAuthorization().called(.never)
            }
        }
    }

    @Test func askingThatHealthCannotDoSaysSoAndTheButtonAsksAgain() async throws {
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
                    .requestMedicationAuthorization().willProduce {
                        DeferredTask { () throws in throw HealthServiceError.cannotAuthorize }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                let words = """
                    Health couldn't show its list just now. Try again. \
                    To change which Headfront reads, open Medications in the Health app, pick one, then tap Data Sources & Access.
                    """
                var buttonDisabled: Bool?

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
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Use your medications for predictions").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        buttonDisabled = try view.find(button: "Use your medications for predictions").isDisabled()
                    }
                }

                #expect(buttonDisabled == false)
                verify(healthService).requestMedicationAuthorization().called(.once)
            }
        }
    }

    @Test func askingOnADeviceWithoutHealthDataSaysSoWithoutAButton() async throws {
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
                    .requestMedicationAuthorization().willProduce {
                        DeferredTask { () throws in throw HealthServiceError.unavailable }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                let words = "This device keeps no Health data."
                var buttonGone: Bool?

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
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Use your medications for predictions").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        buttonGone = (try? view.find(viewWithAccessibilityIdentifier: "useMedications")) == nil
                    }
                }

                #expect(buttonGone == true)
            }
        }
    }

    // HealthKit couldn't say what the person shares: the button is offered, as the sheet shows it.
    @Test func whatThePersonSharesThatHealthCannotSayOffersTheButton() async throws {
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
                    .medicationAccess().willProduce {
                        DeferredTask { () throws -> MedicationAccess in throw HealthServiceError.cannotRead }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                var wordsGone: Bool?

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
                    try await sut.inspection.inspect { view in
                        wordsGone = (try? view.find(viewWithAccessibilityIdentifier: "medicationsAnswer")) == nil
                    }
                }

                #expect(wordsGone == true)
                verify(healthService).requestMedicationAuthorization().called(.never)
            }
        }
    }

    @Test func aDeviceWithoutHealthDataSaysSoWithoutAMedicationButton() async throws {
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
                    .medicationAccess().willProduce { DeferredTask { MedicationAccess.unavailable }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                let words = "This device keeps no Health data."
                var buttonGone: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        buttonGone = (try? view.find(viewWithAccessibilityIdentifier: "useMedications")) == nil
                    }
                }

                #expect(buttonGone == true)
            }
        }
    }

    // Leaving the settings for their sources while HealthKit's medication sheet is up stops waiting
    // for the answer, and the section keeps its step; coming back asks again, and once the person
    // picks one, says how many are shared. The first ask never ends on its own.
    @Test func leavingWhileAskingAndComingBackAsksAgainAndThenSaysHowManyAreShared() async throws {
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
                let asks = Mutex(0)
                let answered = Mutex(false)
                let firstAskShown = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService)
                    .featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                    .medicationAccess().willProduce {
                        DeferredTask { answered.withLock { $0 } ? MedicationAccess.shared(count: 1) : .noneShared }.eraseToAnyUnitOfWork()
                    }
                    .requestMedicationAuthorization().willProduce {
                        let ask = asks.withLock { asks in
                            asks += 1
                            return asks
                        }
                        let unanswered = SingleValueSubject<Void>()
                        return DeferredTask {
                            guard ask == 1 else {
                                answered.withLock { $0 = true }
                                return
                            }
                            try? firstAskShown.send()
                            try await unanswered.execute()
                        }.eraseToAnyUnitOfWork()
                    }
                Container.healthService.register { healthService }
                let words = "Headfront reads the doses of 1 medication you share."
                var found: String?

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
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Use your medications for predictions").tap()
                    }
                    try await firstAskShown.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAbout").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Sources").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Back").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        found = try view.find(text: words).string()
                    }
                }

                #expect(found == words)
                verify(healthService).requestMedicationAuthorization().called(.exactly(2))
                verify(healthService).requestFeatureAuthorization().called(.never)
            }
        }
    }

    // Leaving while the section finds out which medications the person shares stops waiting; coming
    // back finds out again, and offers the button once Health answers.
    @Test func leavingWhileCheckingAndComingBackChecksAgainAndThenOffersTheButton() async throws {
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
                let checks = Mutex(0)
                let firstCheckStarted = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce {
                    let check = checks.withLock { checks in
                        checks += 1
                        return checks
                    }
                    let unanswered = SingleValueSubject<MedicationAccess>()
                    return DeferredTask {
                        guard check == 1 else { return MedicationAccess.noneShared }
                        try? firstCheckStarted.send()
                        return try await unanswered.execute()
                    }.eraseToAnyUnitOfWork()
                }
                Container.healthService.register { healthService }
                var buttonDisabled: Bool?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsData").button().tap()
                    }
                    try await firstCheckStarted.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsAbout").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Sources").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Back").tap()
                    }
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
                    try await sut.inspection.inspect { view in
                        buttonDisabled = try view.find(button: "Use your medications for predictions").isDisabled()
                    }
                }

                #expect(buttonDisabled == false)
                verify(healthService).medicationAccess().called(.exactly(2))
                verify(healthService).requestMedicationAuthorization().called(.never)
            }
        }
    }
}
