import Afluent
import AfluentTesting
import Announcements
import BarometerService
import CalendarService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import Hunches
import LocalNotificationsModule
import MigraineLog
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SummaryWriting
import SwiftUI
import Testing
import TrainingSetModule
import ViewInspector
import WeatherHistory
@testable import InsightsFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// What VoiceOver says once turning on "Tell me when a hunch holds" has ended: the very words under the
// switch, once, and nothing for a switch that was on before. The announcement is made in the same turn
// of the main actor as the words, so a test waits for the words alone.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsHunchAlertAnnouncementTests {
    @Test(arguments: [
        (NotificationPermission.denied, "On, but notifications are off for Headfront. Turn them on in your iPhone's Settings."),
        (.allowed, "On. Once a day at most for each hunch, when it holds now or in the next 12 hours.")
    ])
    func turningOnTheSwitchAnnouncesWhereItStands(answer: NotificationPermission, expectedWords: String) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let owners = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
                    HunchCondition(
                        series: .weatherPressure,
                        measure: .level,
                        direction: .atOrBelow,
                        threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                    ),
                    HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 20.0 * 5 / 9),
                    HunchCondition(series: .relativeHumidity, measure: .twentyFourHourChange, direction: .atOrAbove, threshold: 20)
                ])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce { DeferredTask { [owners] }.eraseToAnyUnitOfWork() }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                given(hunchPreference).turnOn().willProduce { DeferredTask { answer }.eraseToAnyUnitOfWork() }
                Container.hunchNotificationPreference.register { hunchPreference }

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "checkAHunch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    verify(announcements).announce(.any).called(.never)
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "hunchAlertSwitch").find(ViewType.Toggle.self).tap()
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

    @Test func openingTheHunchesWithTheSwitchOnAnnouncesNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogClock.register { clock }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).revision.willReturn(0)
                given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let summaryWriter = MockSummaryWriter()
                given(summaryWriter).write(.any).willProduce { draft in draft.template }
                Container.summaryWriter.register { summaryWriter }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                Container.insightsModel.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.healthUsePreference.register {
                    let on = MockHealthUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.medicationUsePreference.register {
                    let on = MockMedicationUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.insightsClock.register { AnyClock(TestClock()) }
                let owners = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
                    HunchCondition(
                        series: .weatherPressure,
                        measure: .level,
                        direction: .atOrBelow,
                        threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                    ),
                    HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 20.0 * 5 / 9),
                    HunchCondition(series: .relativeHumidity, measure: .twentyFourHourChange, direction: .atOrAbove, threshold: 20)
                ])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce { DeferredTask { [owners] }.eraseToAnyUnitOfWork() }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(true)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expectedWords = "On. Once a day at most for each hunch, when it holds now or in the next 12 hours."

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "checkAHunch")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(announcements).announce(.any).called(.never)
            }
        }
    }
}
