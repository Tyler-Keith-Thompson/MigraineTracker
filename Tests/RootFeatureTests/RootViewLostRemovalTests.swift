import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import CalendarService
import Clocks
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
import LocalNotificationsModule
import LocationService
import MigraineLog
import MigraineLogging
import MigrainePrediction
import MigraineRiskService
import Mockable
import Onboarding
import OptionalFeatures
import PressureHistory
import PressureUnits
import SettingsFeature
import SummaryWriting
import SwiftUI
import Testing
import UsageAnalytics
import ViewInspector
import WeatherHistory
@testable import InsightsFeature
@testable import RootFeature

// The card of an entry whose removal failed once the screen it was asked for on was gone, over every tab.
// See RootViewLostMigraineTests.swift for a save's.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RootViewLostRemovalTests {
    @Test func anEntryNotRemovedShowsOverAnyTabAndTryAgainRemovesItFromTheLogAndHealth() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours).quietHours.willReturn(.standard)
                Container.quietHoursPreference.register { quietHours }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let onboardingRecord = MockOnboardingRecord()
                given(onboardingRecord).seenPages.willReturn(Set(OnboardingPage.allCases))
                Container.onboardingRecord.register { onboardingRecord }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let locationService = MockLocationService()
                Container.barometerService.register { barometerService }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let appended = LockIsolated([MigraineEntry]())
                let failuresLeft = LockIsolated(0)
                // Trying again runs until the test lets it end.
                let removalStarted = SingleValueSubject<Void>()
                let releaseRemoval = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .revision.willProduce { appended.value.count }
                    .entries(in: .any).willProduce { _ in DeferredTask { appended.value }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in DeferredTask { appended.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { entry in
                        DeferredTask {
                            try? removalStarted.send()
                            try await releaseRemoval.execute()
                            let fails = failuresLeft.withValue { left in
                                left -= 1
                                return left >= 0
                            }
                            if fails { throw MigraineLogError.cannotSave }
                            appended.withValue { $0.removeAll { $0.id == entry.id } }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
                // Asked already, so a migraine kept is copied to Health at once.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "RootViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                given(mainKind).isPicked.willReturn(false)
                Container.mainPainKindPreference.register { mainKind }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService)
                    .access.willReturn(.notDetermined)
                    .load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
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
                    .isUntouched.willReturn(true)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.insightsModel.useProduction()
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                Container.insightsCalendar.register { Calendar(identifier: .gregorian) }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                appended.setValue([entry])
                let expectedTitle = "Your migraine wasn't removed"
                let expectedRetryLabel = "Try again to remove your migraine of Tuesday, December 15 at 3:42\u{202F}PM"
                let expectedDismissLabel = "Leave it in your log"
                let expectedLost = "Your migraine wasn't removed. It started Tuesday, December 15 at 3:42\u{202F}PM."
                let expectedDoneTitle = "Migraine removed"
                let expectedDone = "Migraine removed. It started Tuesday, December 15 at 3:42\u{202F}PM."
                var actualTitle: String?
                var actualRetryLabel: String?
                var actualDismissLabel: String?
                var actualRetryIsOff: Bool?
                var actualDismissIsOff: Bool?
                var actualDone: String?
                var actualCloseLabel: String?
                var retryShownOnceDone = true
                var shownOnTheNextTab = true

                let sut = RootView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(hosted) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in try view.find(button: "Settings").tap() }
                    try await sut.inspection.inspect { view in
                        let isShown = try view.find(button: "Settings").accessibilityTraits().contains(.isSelected)
                        try #require(isShown)
                    }
                    // As the screens abandon a removal that failed once they were gone.
                    MigraineLogState.notRemoved(entry).abandon(
                        health: healthService,
                        records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                        lost: Container.lostMigraines(),
                        queue: Container.healthWriteQueue()
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTitle = try view.find(viewWithAccessibilityIdentifier: "lostMigraine").text().string()
                        let retry = try view.find(viewWithAccessibilityIdentifier: "retryLostMigraine")
                        actualRetryLabel = try retry.accessibilityLabel().string()
                        actualDismissLabel = try view.find(viewWithAccessibilityIdentifier: "dismissLostMigraine").accessibilityLabel().string()
                        try retry.button().tap()
                    }
                    try await removalStarted.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Removing…") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualRetryIsOff = try view.find(viewWithAccessibilityIdentifier: "retryLostMigraine").button().isDisabled()
                        actualDismissIsOff = try view.find(viewWithAccessibilityIdentifier: "dismissLostMigraine").button().isDisabled()
                    }
                    try releaseRemoval.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraineDone")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualDone = try view.find(viewWithAccessibilityIdentifier: "lostMigraineDone").find(ViewType.Text.self).string()
                        actualCloseLabel = try view.find(viewWithAccessibilityIdentifier: "dismissLostMigraine").accessibilityLabel().string()
                        retryShownOnceDone = (try? view.find(viewWithAccessibilityIdentifier: "retryLostMigraine")) != nil
                        try view.find(button: "Home").tap()
                    }
                    try await sut.inspection.inspect { view in
                        shownOnTheNextTab = (try? view.find(viewWithAccessibilityIdentifier: "lostMigraineDone")) != nil
                    }
                }
                try await Container.healthWriteQueue().enqueue { }

                #expect(actualTitle == expectedTitle)
                #expect(actualRetryLabel == expectedRetryLabel)
                #expect(actualDismissLabel == expectedDismissLabel)
                #expect(actualRetryIsOff == true)
                #expect(actualDismissIsOff == true)
                #expect(actualDone == expectedDoneTitle)
                #expect(actualCloseLabel == "Close")
                #expect(!retryShownOnceDone)
                #expect(!shownOnTheNextTab)
                #expect(appended.value.isEmpty)
                verify(healthService).delete(.value(entry)).called(.once)
                verify(announcements)
                    .announce(.value(expectedLost)).called(.once)
                    .announce(.value(expectedDone)).called(.once)
            }
        }
    }

    @Test func anEntryThatStillCantBeRemovedKeepsItsCardUntilThePersonLeavesItInTheLog() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours).quietHours.willReturn(.standard)
                Container.quietHoursPreference.register { quietHours }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let onboardingRecord = MockOnboardingRecord()
                given(onboardingRecord).seenPages.willReturn(Set(OnboardingPage.allCases))
                Container.onboardingRecord.register { onboardingRecord }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let locationService = MockLocationService()
                Container.barometerService.register { barometerService }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let appended = LockIsolated([MigraineEntry]())
                let failuresLeft = LockIsolated(1)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .revision.willProduce { appended.value.count }
                    .entries(in: .any).willProduce { _ in DeferredTask { appended.value }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in DeferredTask { appended.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { entry in
                        DeferredTask {
                            let fails = failuresLeft.withValue { left in
                                left -= 1
                                return left >= 0
                            }
                            if fails { throw MigraineLogError.cannotSave }
                            appended.withValue { $0.removeAll { $0.id == entry.id } }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
                // Asked already, so a migraine kept is copied to Health at once.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "RootViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                given(mainKind).isPicked.willReturn(false)
                Container.mainPainKindPreference.register { mainKind }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService)
                    .access.willReturn(.notDetermined)
                    .load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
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
                    .isUntouched.willReturn(true)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.insightsModel.useProduction()
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                Container.insightsCalendar.register { Calendar(identifier: .gregorian) }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
                appended.setValue([entry])
                let expectedAgain = "Your headache still wasn't removed. It started Tuesday, December 15 at 3:42\u{202F}PM."
                let expectedTitle = "Your headache still wasn't removed"
                let expectedEntries = [entry]
                var actualTitle: String?
                var shownAfterDismissal = true

                let sut = RootView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(hosted) {
                    _ = try await started.execute()
                    // As the screens abandon a removal that failed once they were gone.
                    MigraineLogState.notRemoved(entry).abandon(
                        health: healthService,
                        records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                        lost: Container.lostMigraines(),
                        queue: Container.healthWriteQueue()
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "retryLostMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Your headache still wasn't removed") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTitle = try view.find(viewWithAccessibilityIdentifier: "lostMigraine").text().string()
                        try view.find(viewWithAccessibilityIdentifier: "dismissLostMigraine").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        shownAfterDismissal = (try? view.find(viewWithAccessibilityIdentifier: "lostMigraine")) != nil
                    }
                }

                #expect(actualTitle == expectedTitle)
                #expect(!shownAfterDismissal)
                #expect(appended.value == expectedEntries)
                verify(healthService).delete(.any).called(.never)
                verify(announcements).announce(.value(expectedAgain)).called(.once)
            }
        }
    }

    @Test func aSaveAndARemovalLostEachShowInTheirOwnWordsAndAreEachSaid() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours).quietHours.willReturn(.standard)
                Container.quietHoursPreference.register { quietHours }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let onboardingRecord = MockOnboardingRecord()
                given(onboardingRecord).seenPages.willReturn(Set(OnboardingPage.allCases))
                Container.onboardingRecord.register { onboardingRecord }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let locationService = MockLocationService()
                Container.barometerService.register { barometerService }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let appended = LockIsolated([MigraineEntry]())
                let failuresLeft = LockIsolated(0)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .revision.willProduce { appended.value.count }
                    .entries(in: .any).willProduce { _ in DeferredTask { appended.value }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in DeferredTask { appended.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { entry in
                        DeferredTask {
                            let fails = failuresLeft.withValue { left in
                                left -= 1
                                return left >= 0
                            }
                            if fails { throw MigraineLogError.cannotSave }
                            appended.withValue { $0.removeAll { $0.id == entry.id } }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
                // Asked already, so a migraine kept is copied to Health at once.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "RootViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                given(mainKind).isPicked.willReturn(false)
                Container.mainPainKindPreference.register { mainKind }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService)
                    .access.willReturn(.notDetermined)
                    .load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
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
                    .isUntouched.willReturn(true)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.insightsModel.useProduction()
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                Container.insightsCalendar.register { Calendar(identifier: .gregorian) }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let earlier = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920), kind: .jointPain(.knees))
                let expectedTitles = ["Your migraine wasn't saved", "Your joint pain in the knees wasn't removed"]
                let expectedLabels = ["Leave it unsaved", "Leave it in your log"]
                let expectedSaid = [
                    "Your migraine wasn't saved. It started Tuesday, December 15 at 3:42\u{202F}PM.",
                    "Your joint pain in the knees wasn't removed. It started Monday, December 14 at 3:42\u{202F}PM."
                ]
                var actualTitles = [String]()
                var actualLabels = [String]()

                let sut = RootView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(hosted) {
                    _ = try await started.execute()
                    // As the screens abandon a save that failed once they were gone.
                    MigraineLogState.failed(entry).abandon(
                        health: healthService,
                        records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                        lost: Container.lostMigraines(),
                        queue: Container.healthWriteQueue()
                    )
                    // As the screens abandon a removal that failed once they were gone.
                    MigraineLogState.notRemoved(earlier).abandon(
                        health: healthService,
                        records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                        lost: Container.lostMigraines(),
                        queue: Container.healthWriteQueue()
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: "Your joint pain in the knees wasn't removed")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        // ViewInspector sees both layouts ViewThatFits picks from; the scrolling one holds them all too.
                        let card = try view.find(LostMigrainesCard.self).find(ViewType.ScrollView.self)
                        actualTitles = try card.findAll(where: { (try? $0.accessibilityIdentifier()) == "lostMigraine" })
                            .map { try $0.text().string() }
                        actualLabels = try card.findAll(where: { (try? $0.accessibilityIdentifier()) == "dismissLostMigraine" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }

                #expect(actualTitles == expectedTitles)
                #expect(actualLabels == expectedLabels)
                for said in expectedSaid {
                    verify(announcements).announce(.value(said)).called(.once)
                }
                verify(announcements).announce(.any).called(.exactly(2))
            }
        }
    }

    // The card still says it was saved as the removal is lost, so no entry is new to it.
    @Test func anEntrySavedFromTheCardAndThenNotRemovedIsSaidAgainInItsPlace() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let analytics = MockAnalyticsClient()
                given(analytics).isGranted.willReturn(false)
                Container.analyticsClient.register { analytics }
                let matchNotification = MockMatchNotificationPreference()
                given(matchNotification).isOn.willReturn(false)
                Container.matchNotificationPreference.register { matchNotification }
                let quietHours = MockQuietHoursPreference()
                given(quietHours).quietHours.willReturn(.standard)
                Container.quietHoursPreference.register { quietHours }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let onboardingRecord = MockOnboardingRecord()
                given(onboardingRecord).seenPages.willReturn(Set(OnboardingPage.allCases))
                Container.onboardingRecord.register { onboardingRecord }
                Container.optionalFeatureDefaults.useProduction()
                Container.optionalFeaturePreference.useProduction()
                let locationService = MockLocationService()
                Container.barometerService.register { barometerService }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let appended = LockIsolated([MigraineEntry]())
                let failuresLeft = LockIsolated(0)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .revision.willProduce { appended.value.count }
                    .entries(in: .any).willProduce { _ in DeferredTask { appended.value }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in DeferredTask { appended.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { entry in
                        DeferredTask {
                            let fails = failuresLeft.withValue { left in
                                left -= 1
                                return left >= 0
                            }
                            if fails { throw MigraineLogError.cannotSave }
                            appended.withValue { $0.removeAll { $0.id == entry.id } }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
                // Asked already, so a migraine kept is copied to Health at once.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.notRequested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "RootViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                given(mainKind).isPicked.willReturn(false)
                Container.mainPainKindPreference.register { mainKind }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService)
                    .access.willReturn(.notDetermined)
                    .load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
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
                    .isUntouched.willReturn(true)
                    .statusUpdates().willProduce { AsyncStream { _ in } }
                Container.deviceSync.register { deviceSync }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                Container.insightsModel.useProduction()
                Container.hunchStore.register {
                    let none = MockHunchStore()
                    given(none).revision.willReturn(0)
                    given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    return none
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                Container.hunchNotificationPreference.register {
                    let off = MockHunchNotificationPreference()
                    given(off).isOn.willReturn(false)
                    return off
                }
                Container.insightsClock.register { AnyClock(TestClock()) }
                Container.insightsCalendar.register { Calendar(identifier: .gregorian) }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let expectedTitle = "Your migraine wasn't removed"
                let expectedSaid = [
                    "Your migraine wasn't saved. It started Tuesday, December 15 at 3:42\u{202F}PM.",
                    "Migraine saved. It started Tuesday, December 15 at 3:42\u{202F}PM.",
                    "Your migraine wasn't removed. It started Tuesday, December 15 at 3:42\u{202F}PM."
                ]
                var actualTitle: String?
                var stillSaysSaved = true

                let sut = RootView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(hosted) {
                    _ = try await started.execute()
                    // As the screens abandon a save that failed once they were gone.
                    MigraineLogState.failed(entry).abandon(
                        health: healthService,
                        records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                        lost: Container.lostMigraines(),
                        queue: Container.healthWriteQueue()
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "retryLostMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraineDone")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    // As the screens abandon a removal that failed once they were gone.
                    MigraineLogState.notRemoved(entry).abandon(
                        health: healthService,
                        records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                        lost: Container.lostMigraines(),
                        queue: Container.healthWriteQueue()
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTitle = try view.find(viewWithAccessibilityIdentifier: "lostMigraine").text().string()
                        stillSaysSaved = (try? view.find(viewWithAccessibilityIdentifier: "lostMigraineDone")) != nil
                    }
                }

                #expect(actualTitle == expectedTitle)
                #expect(!stillSaysSaved)
                for said in expectedSaid {
                    verify(announcements).announce(.value(said)).called(.once)
                }
                verify(announcements).announce(.any).called(.exactly(3))
            }
        }
    }
}
