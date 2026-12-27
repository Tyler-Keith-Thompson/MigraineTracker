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
import UsageAnalytics
import ViewInspector
@testable import PressureUnits
@testable import SettingsFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The Notifications page over a mocked risk service and quiet hours preference: what a high risk
// does, with the day-ahead precision the service gives at each stage, with none and when it can't
// be read; the hours no question goes out in, read on the locale's clock, picked from their menus
// and tracked through a recording tracker the test sets in the environment; and the caution under
// the forecast switch. The precision itself is MigrainePredictionTests' to pin.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsViewNotificationsTests {
    // 14 of 20 on 10 days: under 9 in 10, so it asks.
    @Test func whileAKindAsksTheStatusSaysHowManyDayAheadPredictionsWereRightSoFar() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .gmt
                let start = Date(timeIntervalSince1970: 1_798_000_000)
                let precisionScores = (0 ..< 20).map { index in
                    PredictionScore(hour: start.addingTimeInterval(Double(index) * 12 * 3_600), isRight: index < 14)
                }
                let precision = DayAheadPrecision(scores: precisionScores, calendar: calendar)
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.announcementService.useProduction()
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
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours)
                    .quietHours.willReturn(.standard)
                    .pick(.any).willReturn()
                Container.quietHoursPreference.register { quietHours }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let riskService = MockMigraineRiskService()
                given(riskService).dayAheadPrecision().willProduce { DeferredTask { [PainKind.migraine.category: precision] }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                let expected = "Headfront asks whether you have a migraine when your risk is high. "
                    + "It won't warn you ahead of time until its day-ahead predictions are right 9 times in 10: 14 of 20 so far."
                var actual: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list; the precision is read as it shows.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let words = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                            guard words == expected else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                    }
                }

                #expect(actual == expected)
                verify(riskService).dayAheadPrecision().called(.once)
            }
        }
    }

    // 19 of 20 on 10 days: 9 in 10 and more, so it warns.
    @Test func onceTheMainKindWarnsTheStatusSaysSoNamingTheKind() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .gmt
                let start = Date(timeIntervalSince1970: 1_798_000_000)
                let precisionScores = (0 ..< 20).map { index in
                    PredictionScore(hour: start.addingTimeInterval(Double(index) * 12 * 3_600), isRight: index < 19)
                }
                let precision = DayAheadPrecision(scores: precisionScores, calendar: calendar)
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.announcementService.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.headache)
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
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours)
                    .quietHours.willReturn(.standard)
                    .pick(.any).willReturn()
                Container.quietHoursPreference.register { quietHours }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let riskService = MockMigraineRiskService()
                given(riskService).dayAheadPrecision().willProduce { DeferredTask { [PainKind.headache.category: precision] }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                let expected = "Headfront now warns you when your headache risk is high for the next 24 hours."
                var actual: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list; the precision is read as it shows.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let words = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                            guard words == expected else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                    }
                }

                #expect(actual == expected)
                verify(riskService).dayAheadPrecision().called(.once)
            }
        }
    }

    // 20 of 20, but on a single day: the minimums aren't met, so it still asks.
    @Test func rightOftenEnoughOnTooFewDaysSaysWhatItStillNeeds() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .gmt
                let start = Date(timeIntervalSince1970: 1_798_000_000)
                let precisionScores = (0 ..< 20).map { index in
                    PredictionScore(hour: start.addingTimeInterval(Double(index) * 1 * 3_600), isRight: index < 20)
                }
                let precision = DayAheadPrecision(scores: precisionScores, calendar: calendar)
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.announcementService.useProduction()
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
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours)
                    .quietHours.willReturn(.standard)
                    .pick(.any).willReturn()
                Container.quietHoursPreference.register { quietHours }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let riskService = MockMigraineRiskService()
                given(riskService).dayAheadPrecision().willProduce { DeferredTask { [PainKind.migraine.category: precision] }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                let expected = "Headfront asks whether you have a migraine when your risk is high. "
                    + "It won't warn you ahead of time until its day-ahead predictions are right 9 times in 10: 20 of 20 so far. "
                    + "It needs at least 20 on 10 different days first."
                var actual: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list; the precision is read as it shows.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let words = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                            guard words == expected else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                    }
                }

                #expect(actual == expected)
                verify(riskService).dayAheadPrecision().called(.once)
            }
        }
    }

    // No kind logged yet: the read answers with no precision at all.
    @Test func withNoPredictionsYetTheStatusSaysHowItWorksWithoutCounts() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.announcementService.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.jointPain(.knees))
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
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours)
                    .quietHours.willReturn(.standard)
                    .pick(.any).willReturn()
                Container.quietHoursPreference.register { quietHours }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let riskService = MockMigraineRiskService()
                given(riskService).dayAheadPrecision().willProduce {
                    DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                let expected = "Headfront asks whether you have joint pain when your risk is high. "
                    + "Once its day-ahead predictions are right 9 times in 10, it warns you ahead of time instead."
                var actual: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list; the precision is read as it shows.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let words = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                            guard words == expected else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                    }
                }

                #expect(actual == expected)
                verify(riskService).dayAheadPrecision().called(.once)
            }
        }
    }

    // The log can't be opened: the counts are unknown, and the page says how it works.
    @Test func whenTheLogCannotBeReadTheStatusSaysHowItWorksWithoutCounts() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.announcementService.useProduction()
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
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours)
                    .quietHours.willReturn(.standard)
                    .pick(.any).willReturn()
                Container.quietHoursPreference.register { quietHours }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let riskService = MockMigraineRiskService()
                given(riskService).dayAheadPrecision().willProduce {
                    DeferredTask { () throws -> [PainKind.Category: DayAheadPrecision] in throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                let expected = "Headfront asks whether you have a migraine when your risk is high. "
                    + "Once its day-ahead predictions are right 9 times in 10, it warns you ahead of time instead."
                var actual: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list; the precision is read as it shows.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let words = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                            guard words == expected else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                    }
                }

                #expect(actual == expected)
                verify(riskService).dayAheadPrecision().called(.once)
            }
        }
    }

    // The main kind warns; headaches ask with counts and back pain has no predictions yet, in kind order.
    @Test func withAnotherKindLoggedEachOtherKindGetsALineOfItsOwn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .gmt
                let start = Date(timeIntervalSince1970: 1_798_000_000)
                let warningScores = (0 ..< 20).map { index in
                    PredictionScore(hour: start.addingTimeInterval(Double(index) * 12 * 3_600), isRight: index < 19)
                }
                let warning = DayAheadPrecision(scores: warningScores, calendar: calendar)
                let askingScores = (0 ..< 5).map { index in
                    PredictionScore(hour: start.addingTimeInterval(Double(index) * 12 * 3_600), isRight: index < 3)
                }
                let asking = DayAheadPrecision(scores: askingScores, calendar: calendar)
                let none = DayAheadPrecision(scores: [], calendar: calendar)
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.announcementService.useProduction()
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
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours)
                    .quietHours.willReturn(.standard)
                    .pick(.any).willReturn()
                Container.quietHoursPreference.register { quietHours }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let riskService = MockMigraineRiskService()
                let precisions = [PainKind.migraine.category: warning, PainKind.headache.category: asking, PainKind.backPain.category: none]
                given(riskService).dayAheadPrecision().willProduce { DeferredTask { precisions }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                let expected = "Headfront now warns you when your migraine risk is high for the next 24 hours."
                let expectedOthers = ["Headache: asks; 3 of 5 day-ahead predictions right so far.", "Back pain: asks; no day-ahead predictions yet."]
                var actualOthers: [String]?
                var actual: String?

                let sut = SettingsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    // Its page, pushed from the list; the precision is read as it shows.
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let words = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                            guard words == expected else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "notificationStatus").find(ViewType.Text.self).string()
                        actualOthers = try? view.find(viewWithAccessibilityIdentifier: "notificationStatusOtherKinds")
                            .findAll(ViewType.Text.self).map { try $0.string() }
                    }
                }

                #expect(actual == expected)
                #expect(actualOthers == expectedOthers)
                verify(riskService).dayAheadPrecision().called(.once)
            }
        }
    }

    // Kept as 23:00 to 07:00, on a 12-hour clock.
    @Test func theQuietHoursShowAsPickedOnATwelveHourClock() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let stored = try QuietHours(start: 23 * 60, end: 7 * 60)
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.announcementService.useProduction()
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
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours)
                    .quietHours.willReturn(stored)
                    .pick(.any).willReturn()
                Container.quietHoursPreference.register { quietHours }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let riskService = MockMigraineRiskService()
                given(riskService).dayAheadPrecision().willProduce {
                    DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                let expectedStart = "11\u{202F}PM"
                let expectedEnd = "7\u{202F}AM"
                let expectedWords = "No question or warning goes out from 11\u{202F}PM until 7\u{202F}AM. "
                    + "If your risk was high meanwhile, Headfront asks about it after 7\u{202F}AM."
                var actualStart: String?
                var actualEnd: String?
                var actualWords: String?

                let sut = SettingsView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualStart = try view.find(viewWithAccessibilityIdentifier: "quietHoursStart").accessibilityValue().string()
                        actualEnd = try view.find(viewWithAccessibilityIdentifier: "quietHoursEnd").accessibilityValue().string()
                        actualWords = try view.find(viewWithAccessibilityIdentifier: "quietHoursStatus").find(ViewType.Text.self).string()
                    }
                }

                #expect(actualStart == expectedStart)
                #expect(actualEnd == expectedEnd)
                #expect(actualWords == expectedWords)
                verify(quietHours).pick(.any).called(.never)
            }
        }
    }

    // The same hours where the locale's clock runs to 24.
    @Test func theQuietHoursShowAsPickedOnATwentyFourHourClock() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let stored = try QuietHours(start: 23 * 60, end: 7 * 60)
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.announcementService.useProduction()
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
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours)
                    .quietHours.willReturn(stored)
                    .pick(.any).willReturn()
                Container.quietHoursPreference.register { quietHours }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let riskService = MockMigraineRiskService()
                given(riskService).dayAheadPrecision().willProduce {
                    DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                let expectedStart = "23:00"
                let expectedEnd = "07:00"
                let expectedWords = "No question or warning goes out from 23:00 until 07:00. "
                    + "If your risk was high meanwhile, Headfront asks about it after 07:00."
                var actualStart: String?
                var actualEnd: String?
                var actualWords: String?

                let sut = SettingsView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_GB"))) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualStart = try view.find(viewWithAccessibilityIdentifier: "quietHoursStart").accessibilityValue().string()
                        actualEnd = try view.find(viewWithAccessibilityIdentifier: "quietHoursEnd").accessibilityValue().string()
                        actualWords = try view.find(viewWithAccessibilityIdentifier: "quietHoursStatus").find(ViewType.Text.self).string()
                    }
                }

                #expect(actualStart == expectedStart)
                #expect(actualEnd == expectedEnd)
                #expect(actualWords == expectedWords)
                verify(quietHours).pick(.any).called(.never)
            }
        }
    }

    // From the standard 10 PM to 8 AM, 9 PM picked as the start.
    @Test func pickingTheStartHourKeepsItSaysSoAndIsTracked() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    let analytics = MockAnalyticsClient()
                    given(analytics).isGranted.willReturn(false)
                    Container.analyticsClient.register { analytics }
                    Container.announcementService.useProduction()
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
                    let matchNotification = MockMatchNotificationPreference()
                    given(matchNotification).isOn.willReturn(false)
                    Container.matchNotificationPreference.register { matchNotification }
                    let quietHours = MockQuietHoursPreference()
                    given(quietHours)
                        .quietHours.willReturn(.standard)
                        .pick(.any).willReturn()
                    Container.quietHoursPreference.register { quietHours }
                    Container.optionalFeatureDefaults.useProduction()
                    Container.optionalFeaturePreference.useProduction()
                    let riskService = MockMigraineRiskService()
                    given(riskService).dayAheadPrecision().willProduce {
                        DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
                    }
                    Container.migraineRiskService.register { riskService }
                    let expected = try QuietHours(start: 21 * 60, end: 8 * 60)
                    let expectedWords = "No question or warning goes out from 9\u{202F}PM until 8\u{202F}AM. "
                        + "If your risk was high meanwhile, Headfront asks about it after 8\u{202F}AM."
                    var actualWords: String?

                    let sut = SettingsView()
                    try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US")).tracker(tracker)) {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "quietHoursStart").find(ViewType.Picker.self).select(value: 21)
                        }
                        try await sut.inspection.inspect { view in
                            actualWords = try view.find(viewWithAccessibilityIdentifier: "quietHoursStatus").find(ViewType.Text.self).string()
                        }
                    }

                    #expect(actualWords == expectedWords)
                    verify(quietHours).pick(.value(expected)).called(.once)
                }
            }
            let expected = [QuietHoursPicked()]

            let actual = tracked.events(of: QuietHoursPicked.self)
            #expect(actual == expected)
        }
    }

    // From the standard 10 PM to 8 AM, 6 AM picked as the end.
    @Test func pickingTheEndHourKeepsItAndIsTracked() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    let analytics = MockAnalyticsClient()
                    given(analytics).isGranted.willReturn(false)
                    Container.analyticsClient.register { analytics }
                    Container.announcementService.useProduction()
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
                    let matchNotification = MockMatchNotificationPreference()
                    given(matchNotification).isOn.willReturn(false)
                    Container.matchNotificationPreference.register { matchNotification }
                    let quietHours = MockQuietHoursPreference()
                    given(quietHours)
                        .quietHours.willReturn(.standard)
                        .pick(.any).willReturn()
                    Container.quietHoursPreference.register { quietHours }
                    Container.optionalFeatureDefaults.useProduction()
                    Container.optionalFeaturePreference.useProduction()
                    let riskService = MockMigraineRiskService()
                    given(riskService).dayAheadPrecision().willProduce {
                        DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
                    }
                    Container.migraineRiskService.register { riskService }
                    let expected = try QuietHours(start: 22 * 60, end: 6 * 60)
                    let expectedWords = "No question or warning goes out from 10\u{202F}PM until 6\u{202F}AM. "
                        + "If your risk was high meanwhile, Headfront asks about it after 6\u{202F}AM."
                    var actualWords: String?

                    let sut = SettingsView()
                    try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US")).tracker(tracker)) {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "quietHoursEnd").find(ViewType.Picker.self).select(value: 6)
                        }
                        try await sut.inspection.inspect { view in
                            actualWords = try view.find(viewWithAccessibilityIdentifier: "quietHoursStatus").find(ViewType.Text.self).string()
                        }
                    }

                    #expect(actualWords == expectedWords)
                    verify(quietHours).pick(.value(expected)).called(.once)
                }
            }
            let expected = [QuietHoursPicked()]

            let actual = tracked.events(of: QuietHoursPicked.self)
            #expect(actual == expected)
        }
    }

    // The end picked at the start's hour: no quiet hours at all.
    @Test func anEndPickedEqualToTheStartLeavesNoQuietHours() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    let analytics = MockAnalyticsClient()
                    given(analytics).isGranted.willReturn(false)
                    Container.analyticsClient.register { analytics }
                    Container.announcementService.useProduction()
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
                    let matchNotification = MockMatchNotificationPreference()
                    given(matchNotification).isOn.willReturn(false)
                    Container.matchNotificationPreference.register { matchNotification }
                    let quietHours = MockQuietHoursPreference()
                    given(quietHours)
                        .quietHours.willReturn(.standard)
                        .pick(.any).willReturn()
                    Container.quietHoursPreference.register { quietHours }
                    Container.optionalFeatureDefaults.useProduction()
                    Container.optionalFeaturePreference.useProduction()
                    let riskService = MockMigraineRiskService()
                    given(riskService).dayAheadPrecision().willProduce {
                        DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
                    }
                    Container.migraineRiskService.register { riskService }
                    let expected = try QuietHours(start: 22 * 60, end: 22 * 60)
                    let expectedWords = "Notifications can come at any hour."
                    var actualWords: String?

                    let sut = SettingsView()
                    try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US")).tracker(tracker)) {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "quietHoursEnd").find(ViewType.Picker.self).select(value: 22)
                        }
                        try await sut.inspection.inspect { view in
                            actualWords = try view.find(viewWithAccessibilityIdentifier: "quietHoursStatus").find(ViewType.Text.self).string()
                        }
                    }

                    #expect(actualWords == expectedWords)
                    verify(quietHours).pick(.value(expected)).called(.once)
                }
            }
            let expected = [QuietHoursPicked()]

            let actual = tracked.events(of: QuietHoursPicked.self)
            #expect(actual == expected)
        }
    }

    // 10 PM picked again as the start.
    @Test func pickingTheHourAlreadyPickedKeepsNothingAndTracksNothing() async throws {
        try await withMainSerialExecutor {
            let tracked = try await withRecordingTracker { tracker in
                try await withTestContainer {
                    let analytics = MockAnalyticsClient()
                    given(analytics).isGranted.willReturn(false)
                    Container.analyticsClient.register { analytics }
                    Container.announcementService.useProduction()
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
                    let matchNotification = MockMatchNotificationPreference()
                    given(matchNotification).isOn.willReturn(false)
                    Container.matchNotificationPreference.register { matchNotification }
                    let quietHours = MockQuietHoursPreference()
                    given(quietHours)
                        .quietHours.willReturn(.standard)
                        .pick(.any).willReturn()
                    Container.quietHoursPreference.register { quietHours }
                    Container.optionalFeatureDefaults.useProduction()
                    Container.optionalFeaturePreference.useProduction()
                    let riskService = MockMigraineRiskService()
                    given(riskService).dayAheadPrecision().willProduce {
                        DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
                    }
                    Container.migraineRiskService.register { riskService }
                    let expectedWords = "No question or warning goes out from 10\u{202F}PM until 8\u{202F}AM. "
                        + "If your risk was high meanwhile, Headfront asks about it after 8\u{202F}AM."
                    var actualWords: String?

                    let sut = SettingsView()
                    try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US")).tracker(tracker)) {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "quietHoursStart").find(ViewType.Picker.self).select(value: 22)
                        }
                        try await sut.inspection.inspect { view in
                            actualWords = try view.find(viewWithAccessibilityIdentifier: "quietHoursStatus").find(ViewType.Text.self).string()
                        }
                    }

                    #expect(actualWords == expectedWords)
                    verify(quietHours).pick(.any).called(.never)
                }
            }
            let expected = [QuietHoursPicked]()

            let actual = tracked.events(of: QuietHoursPicked.self)
            #expect(actual == expected)
        }
    }

    // Under the forecast notification's switch, naming the main kind.
    @Test func theForecastSwitchSaysAForecastCanBringOnTheMainKind() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                Container.announcementService.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.headache)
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
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours)
                    .quietHours.willReturn(.standard)
                    .pick(.any).willReturn()
                Container.quietHoursPreference.register { quietHours }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let riskService = MockMigraineRiskService()
                given(riskService).dayAheadPrecision().willProduce {
                    DeferredTask { [PainKind.Category: DayAheadPrecision]() }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                let expected = "A forecast can bring on a headache for some people."
                var actual: String?

                let sut = SettingsView()
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "matchNotificationCaution").find(ViewType.Text.self).string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }
}
