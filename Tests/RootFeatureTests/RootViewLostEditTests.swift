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

// The card of a change of an entry's start, kind or triggers that failed once the screen it was made on was
// gone. See RootViewLostMigraineTests.swift for a save's.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RootViewLostEditTests {
    // The first try fails too, so the card's words for each standing show, and the second makes the change.
    @Test(arguments: [
        EntryEdit.start(Date(timeIntervalSince1970: 1_797_336_000)), .kind(.jointPain(.knees)), .triggers(Triggers([.stress]))
    ])
    func aChangeNotMadeShowsInItsOwnWordsAndTryAgainMakesIt(edit: EntryEdit) async throws {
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
                    .updateStart(of: .any, to: .any).willProduce { entry, _ in
                        DeferredTask {
                            let fails = failuresLeft.withValue { left in
                                left -= 1
                                return left >= 0
                            }
                            if fails { throw MigraineLogError.cannotSave }
                            appended.withValue { $0 = $0.map { $0.id == entry.id ? edit.applied(to: $0) : $0 } }
                        }.eraseToAnyUnitOfWork()
                    }
                    .updateKind(of: .any, to: .any).willProduce { entry, _ in
                        DeferredTask {
                            let fails = failuresLeft.withValue { left in
                                left -= 1
                                return left >= 0
                            }
                            if fails { throw MigraineLogError.cannotSave }
                            appended.withValue { $0 = $0.map { $0.id == entry.id ? edit.applied(to: $0) : $0 } }
                        }.eraseToAnyUnitOfWork()
                    }
                    .updateTriggers(of: .any, to: .any).willProduce { entry, _ in
                        DeferredTask {
                            let fails = failuresLeft.withValue { left in
                                left -= 1
                                return left >= 0
                            }
                            if fails { throw MigraineLogError.cannotSave }
                            appended.withValue { $0 = $0.map { $0.id == entry.id ? edit.applied(to: $0) : $0 } }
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
                let (expectedLost, expectedAgain, expectedDone) = switch edit {
                case .start: (
                    "The new time of your headache wasn't saved. The log still says Tuesday, December 15 at 3:42\u{202F}PM.",
                    "The new time of your headache still wasn't saved. The log still says Tuesday, December 15 at 3:42\u{202F}PM.",
                    "The new time of your headache was saved. It started Tuesday, December 15 at 12:00\u{202F}PM."
                )
                case .kind: (
                    "Your headache wasn't changed to joint pain in the knees. It started Tuesday, December 15 at 3:42\u{202F}PM.",
                    "Your headache still wasn't changed to joint pain in the knees. It started Tuesday, December 15 at 3:42\u{202F}PM.",
                    "Changed to joint pain in the knees. It started Tuesday, December 15 at 3:42\u{202F}PM."
                )
                case .triggers: (
                    "What came before your headache wasn't saved. It started Tuesday, December 15 at 3:42\u{202F}PM.",
                    "What came before your headache still wasn't saved. It started Tuesday, December 15 at 3:42\u{202F}PM.",
                    "What came before your headache was saved. It started Tuesday, December 15 at 3:42\u{202F}PM."
                )
                }
                let expectedEntries = [edit.applied(to: entry)]
                // The card's title and detail, its first texts, as each stands: the card holds each layout it picks from.
                var actual = [String]()

                let sut = RootView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(hosted) {
                    _ = try await started.execute()
                    // As the screens abandon a change that failed once they were gone.
                    Container.lostMigraines().abandon(edit, to: entry, isMade: false)
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let texts = try view.find(LostMigrainesCard.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actual.append(texts.prefix(2).joined(separator: ". "))
                        try view.find(viewWithAccessibilityIdentifier: "retryLostMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(ViewType.Text.self, where: { try $0.string().contains(" still wasn't ") })
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let texts = try view.find(LostMigrainesCard.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actual.append(texts.prefix(2).joined(separator: ". "))
                        try view.find(viewWithAccessibilityIdentifier: "retryLostMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "lostMigraineDone")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let texts = try view.find(LostMigrainesCard.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actual.append(texts.prefix(2).joined(separator: ". "))
                    }
                }

                #expect(actual == [expectedLost, expectedAgain, expectedDone])
                #expect(appended.value == expectedEntries)
                verify(announcements)
                    .announce(.value(expectedLost)).called(.once)
                    .announce(.value(expectedAgain)).called(.once)
                    .announce(.value(expectedDone)).called(.once)
                    .announce(.any).called(3)
            }
        }
    }
}
