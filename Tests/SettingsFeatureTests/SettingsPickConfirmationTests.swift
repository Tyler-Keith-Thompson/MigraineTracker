import Afluent
import Announcements
import BarometerService
import CalendarService
import Clocks
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import LocationService
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Mockable
import Onboarding
import OptionalFeatures
import SwiftUI
import Testing
import UsageAnalytics
import ViewInspector
@testable import PressureUnits
@testable import SettingsFeature

// What each page says once the person picks on it: that the pick is in use, on screen under its
// choices and to VoiceOver, and that the next pick needs nothing tapped first. See
// SettingsViewTests.swift for withMainSerialExecutor and for how the screen is set up; the
// preferences are mocks, as what they keep is their own tests' to pin.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SettingsPickConfirmationTests {
    @Test func eachUnitPickedSaysItIsInUseUntilTheNextPickOrUntilThePageIsLeft() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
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
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference)
                    .unit.willReturn(.inchesOfMercury)
                    .setUnit(.any).willReturn()
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind)
                    .kind.willReturn(.migraine)
                    .setKind(.any).willReturn()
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
                given(temperaturePreference)
                    .unit.willReturn(.fahrenheit)
                    .setUnit(.any).willReturn()
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expectedPressure = "Every pressure now shows in hectopascals."
                let expectedTemperature = "Every temperature now shows in degrees Celsius."
                var shownBefore = true
                var afterPressure: [String] = []
                var afterTemperature: [String] = []
                var shownOnceBack = true

                let sut = SettingsView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsUnits").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        shownBefore = (try? view.find(viewWithAccessibilityIdentifier: "settingsPickInUse")) != nil
                        try view.find(button: "Hectopascals (hPa)").tap()
                    }
                    try await sut.inspection.inspect { view in
                        afterPressure = view.findAll(ViewType.Text.self).compactMap { try? $0.string() }.filter { $0.contains(" now ") }
                        try view.find(button: "Celsius (°C)").tap()
                    }
                    try await sut.inspection.inspect { view in
                        afterTemperature = view.findAll(ViewType.Text.self).compactMap { try? $0.string() }.filter { $0.contains(" now ") }
                    }
                    // The back button is the navigation stack's own, which ViewInspector can't tap.
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.NavigationStack.self).scrollView(0).navigationDestination().set(isPresented: false)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsUnits").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        shownOnceBack = (try? view.find(viewWithAccessibilityIdentifier: "settingsPickInUse")) != nil
                    }
                }

                #expect(!shownBefore)
                #expect(afterPressure == [expectedPressure])
                #expect(afterTemperature == [expectedTemperature])
                #expect(!shownOnceBack)
                verify(announcements)
                    .announce(.value(expectedPressure)).called(.once)
                    .announce(.value(expectedTemperature)).called(.once)
            }
        }
    }

    @Test func aMainKindPickedSaysOneTapLogsItAndOtherAsksItsNameWithNoneShown() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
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
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference)
                    .unit.willReturn(.inchesOfMercury)
                    .setUnit(.any).willReturn()
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind)
                    .kind.willReturn(.migraine)
                    .setKind(.any).willReturn()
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
                given(temperaturePreference)
                    .unit.willReturn(.fahrenheit)
                    .setUnit(.any).willReturn()
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expectedListed = "Home and your watch now log joint pain with one tap."
                let expectedProblem = "Type a name first."
                let expectedOther = "Home and your watch now log Sinus pain with one tap."
                var afterListed: [String] = []
                var whileNaming: [String] = []
                var afterOther: [String] = []

                let sut = SettingsView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsMainKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: "Joint pain").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        afterListed = view.findAll(ViewType.Text.self).compactMap { try? $0.string() }.filter { $0.contains(" now ") }
                        try view.find(viewWithAccessibilityLabel: "Other").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        whileNaming = view.findAll(ViewType.Text.self).compactMap { try? $0.string() }.filter { $0.contains(" now ") }
                        try view.find(button: "Use this name").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.TextField.self).setInput("Sinus pain")
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Use this name").tap()
                    }
                    try await sut.inspection.inspect { view in
                        afterOther = view.findAll(ViewType.Text.self).compactMap { try? $0.string() }.filter { $0.contains(" now ") }
                    }
                }

                #expect(afterListed == [expectedListed])
                #expect(whileNaming.isEmpty)
                #expect(afterOther == [expectedOther])
                verify(announcements)
                    .announce(.value(expectedListed)).called(.once)
                    .announce(.value(expectedProblem)).called(.once)
                    .announce(.value(expectedOther)).called(.once)
            }
        }
    }

    // From the standard 10 PM to 8 AM: 9 PM picked as the start, then as the end too, which is none.
    @Test func theQuietHoursPickedSayTheyAreInUseAndTheNextPickReplacesIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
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
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference)
                    .unit.willReturn(.inchesOfMercury)
                    .setUnit(.any).willReturn()
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind)
                    .kind.willReturn(.migraine)
                    .setKind(.any).willReturn()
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
                given(temperaturePreference)
                    .unit.willReturn(.fahrenheit)
                    .setUnit(.any).willReturn()
                Container.temperatureUnitPreference.register { temperaturePreference }
                let expectedHours = "Quiet hours now run from 9\u{202F}PM until 8\u{202F}AM."
                let expectedOff = "Quiet hours are now off."
                var shownBefore = true
                var actualHours: String?
                var actualOff: String?

                let sut = SettingsView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "settingsNotifications").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        shownBefore = (try? view.find(viewWithAccessibilityIdentifier: "settingsPickInUse")) != nil
                        try view.find(viewWithAccessibilityIdentifier: "quietHoursStart").find(ViewType.Picker.self).select(value: 21)
                    }
                    try await sut.inspection.inspect { view in
                        actualHours = try view.find(viewWithAccessibilityIdentifier: "settingsPickInUse").find(ViewType.Text.self).string()
                        try view.find(viewWithAccessibilityIdentifier: "quietHoursEnd").find(ViewType.Picker.self).select(value: 21)
                    }
                    try await sut.inspection.inspect { view in
                        actualOff = try view.find(viewWithAccessibilityIdentifier: "settingsPickInUse").find(ViewType.Text.self).string()
                    }
                }

                #expect(!shownBefore)
                #expect(actualHours == expectedHours)
                #expect(actualOff == expectedOff)
                verify(announcements)
                    .announce(.value(expectedHours)).called(.once)
                    .announce(.value(expectedOff)).called(.once)
            }
        }
    }
}
