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
import HomeFeature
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

// Where the card of the entries lost shows at the accessibility text sizes: in the screen's place, over it,
// while one is still to be saved. See RootViewLostMigraineTests.swift for how an entry is lost.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RootViewLostMigraineLargeTextTests {
    // Home reads the barometer from when it appears, so one made again would ask for the readings again.
    @Test(arguments: [DynamicTypeSize.accessibility1, .accessibility5])
    func atAnAccessibilitySizeTheCardTakesTheScreensPlaceAndDismissingItBringsTheScreenBackAsItWas(size: DynamicTypeSize) async throws {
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
                    .append(.any).willProduce { entry in
                        DeferredTask {
                            let fails = failuresLeft.withValue { left in
                                left -= 1
                                return left >= 0
                            }
                            if fails { throw MigraineLogError.cannotSave }
                            appended.withValue { $0.append(entry) }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
                // Asked already, so a migraine kept is copied to Health at once.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                var isCovered = false
                var isHidden = false
                var hasBar = false
                var isCoveredAfter = true
                var isHiddenAfter = true

                let sut = RootView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .environment(\.dynamicTypeSize, size)
                try await ViewHosting.host(hosted) {
                    _ = try await started.execute()
                    // As HomeView abandons a save that failed once the screen was gone.
                    MigraineLogState.failed(entry).abandon(
                        health: healthService,
                        records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                        lost: Container.lostMigraines(),
                        queue: Container.healthWriteQueue()
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(LostMigrainesCover.self).find(viewWithAccessibilityIdentifier: "lostMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        isCovered = (try? view.find(LostMigrainesCover.self)) != nil
                        isHidden = (try? view.find(where: {
                            (try? $0.accessibilityHidden()) == true && (try? $0.find(HomeView.self)) != nil
                        })) != nil
                        hasBar = (try? view.find(button: "Settings")) != nil
                        // Once on the screen, not over it and in its place.
                        #expect(view.findAll(LostMigrainesCard.self).count == 1)
                        try view.find(viewWithAccessibilityIdentifier: "dismissLostMigraine").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        isCoveredAfter = (try? view.find(LostMigrainesCover.self)) != nil
                        isHiddenAfter = (try? view.find(where: {
                            (try? $0.accessibilityHidden()) == true && (try? $0.find(HomeView.self)) != nil
                        })) != nil
                    }
                }

                #expect(isCovered)
                #expect(isHidden)
                #expect(hasBar)
                #expect(!isCoveredAfter)
                #expect(!isHiddenAfter)
                verify(barometerService).readings().called(.once)
            }
        }
    }

    // Saved, it is still said there: over the screen, the card would have no room to be read.
    @Test func atAnAccessibilitySizeTheCardStaysInTheScreensPlaceOnceTheMigraineIsSavedUntilItIsClosed() async throws {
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
                let appendsStarted = LockIsolated(0)
                let firstMayEnd = SingleValueSubject<Void>()
                let secondMayEnd = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .revision.willProduce { appended.value.count }
                    .entries(in: .any).willProduce { _ in DeferredTask { appended.value }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask {
                            // Held at the gate of its try, so the screen is read while it is saved.
                            let gate = appendsStarted.withValue { count in
                                count += 1
                                return count == 1 ? firstMayEnd : secondMayEnd
                            }
                            try await gate.execute()
                            let fails = failuresLeft.withValue { left in
                                left -= 1
                                return left >= 0
                            }
                            if fails { throw MigraineLogError.cannotSave }
                            appended.withValue { $0.append(entry) }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
                // Asked already, so a migraine kept is copied to Health at once.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let expectedTitles = ["Saving…", "Your migraine still wasn't saved", "Saving…"]
                var actualTitles = [String?]()
                var isCoveredOnceSaved = false
                var isCoveredOnceClosed = true
                var isHiddenOnceClosed = true

                let sut = RootView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .environment(\.dynamicTypeSize, .accessibility3)
                try await ViewHosting.host(hosted) {
                    _ = try await started.execute()
                    // As HomeView abandons a save that failed once the screen was gone.
                    MigraineLogState.failed(entry).abandon(
                        health: healthService,
                        records: HealthSyncRecords(unkept: Container.unkeptMigraines(), removals: Container.pendingHealthRemovals()),
                        lost: Container.lostMigraines(),
                        queue: Container.healthWriteQueue()
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(LostMigrainesCover.self).find(viewWithAccessibilityIdentifier: "retryLostMigraine").button().tap()
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let title = try? view.find(LostMigrainesCover.self).find(viewWithAccessibilityIdentifier: "lostMigraine")
                        actualTitles.append(try title?.text().string())
                    }
                    try firstMayEnd.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(LostMigrainesCover.self).find(text: "Your migraine still wasn't saved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let title = try? view.find(LostMigrainesCover.self).find(viewWithAccessibilityIdentifier: "lostMigraine")
                        actualTitles.append(try title?.text().string())
                        try view.find(viewWithAccessibilityIdentifier: "retryLostMigraine").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        let title = try? view.find(LostMigrainesCover.self).find(viewWithAccessibilityIdentifier: "lostMigraine")
                        actualTitles.append(try title?.text().string())
                    }
                    try secondMayEnd.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraineDone")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let cover = try? view.find(LostMigrainesCover.self)
                        isCoveredOnceSaved = (try? cover?.find(viewWithAccessibilityIdentifier: "lostMigraineDone")) != nil
                        try view.find(viewWithAccessibilityIdentifier: "dismissLostMigraine").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        isCoveredOnceClosed = (try? view.find(LostMigrainesCover.self)) != nil
                        isHiddenOnceClosed = (try? view.find(where: {
                            (try? $0.accessibilityHidden()) == true && (try? $0.find(HomeView.self)) != nil
                        })) != nil
                    }
                }

                #expect(actualTitles == expectedTitles)
                #expect(isCoveredOnceSaved)
                #expect(!isCoveredOnceClosed)
                #expect(!isHiddenOnceClosed)
                #expect(appended.value == [entry])
            }
        }
    }

    @Test func atTheOtherSizesTheCardStaysOverTheScreen() async throws {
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
                    .append(.any).willProduce { entry in
                        DeferredTask {
                            let fails = failuresLeft.withValue { left in
                                left -= 1
                                return left >= 0
                            }
                            if fails { throw MigraineLogError.cannotSave }
                            appended.withValue { $0.append(entry) }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
                // Asked already, so a migraine kept is copied to Health at once.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                var isCovered = true
                var isHidden = true

                let sut = RootView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .environment(\.dynamicTypeSize, .xxxLarge)
                try await ViewHosting.host(hosted) {
                    _ = try await started.execute()
                    // As HomeView abandons a save that failed once the screen was gone.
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
                        isCovered = (try? view.find(LostMigrainesCover.self)) != nil
                        isHidden = (try? view.find(where: {
                            (try? $0.accessibilityHidden()) == true && (try? $0.find(HomeView.self)) != nil
                        })) != nil
                    }
                }

                #expect(!isCovered)
                #expect(!isHidden)
            }
        }
    }
}
