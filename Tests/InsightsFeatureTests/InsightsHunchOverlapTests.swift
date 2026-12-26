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

// One state serves every hunch, so a second action started while one runs would drop what the first ends
// in. See InsightsHunchConfirmationTests.swift for how the screen is set up.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsHunchOverlapTests {
    @Test func anotherHunchCantBeDeletedUntilTheDeleteRunningSaysWhatItEndedIn() async throws {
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
                let first = try Hunch(kinds: .all, conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let second = try Hunch(kinds: .all, conditions: [
                    HunchCondition(series: .relativeHumidity, measure: .level, direction: .atOrAbove, threshold: 80)
                ])
                let ending = SingleValueSubject<Void>()
                let kept = LockIsolated([Hunch]([first, second]))
                let changes = LockIsolated(0)
                let hunchStore = MockHunchStore()
                given(hunchStore)
                    .revision.willProduce { changes.value }
                    .hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                    .keep(.any).willProduce { hunch in
                        DeferredTask {
                            kept.withValue { hunches in
                                if let place = hunches.firstIndex(where: { $0.id == hunch.id }) {
                                    hunches[place] = hunch
                                } else {
                                    hunches.append(hunch)
                                }
                            }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { id in
                        DeferredTask {
                            try await ending.execute()
                            kept.withValue { $0.removeAll { $0.id == id } }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "Hunch deleted"
                var offMeanwhile = false
                var actual: String?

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
                    try await inspection.inspect { view in
                        try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteHunch" })[1].tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "confirmDeleteHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        let other = view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteHunch" })[0]
                        offMeanwhile = other.isDisabled()
                        // A tap on a button that is off throws and does nothing.
                        try? other.tap()
                    }
                    try ending.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "hunchRemoved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "hunchRemoved").find(ViewType.Text.self).string()
                    }
                }

                #expect(offMeanwhile)
                #expect(actual == expected)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    @Test func anotherHunchCantBeEditedUntilTheSaveRunningSaysWhatItEndedIn() async throws {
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
                let first = try Hunch(kinds: .all, conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let second = try Hunch(kinds: .all, conditions: [
                    HunchCondition(series: .relativeHumidity, measure: .level, direction: .atOrAbove, threshold: 80)
                ])
                let ending = SingleValueSubject<Void>()
                let kept = LockIsolated([Hunch]([first, second]))
                let changes = LockIsolated(0)
                let hunchStore = MockHunchStore()
                given(hunchStore)
                    .revision.willProduce { changes.value }
                    .hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                    .keep(.any).willProduce { hunch in
                        DeferredTask {
                            try await ending.execute()
                            kept.withValue { hunches in
                                if let place = hunches.firstIndex(where: { $0.id == hunch.id }) {
                                    hunches[place] = hunch
                                } else {
                                    hunches.append(hunch)
                                }
                            }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { id in
                        DeferredTask {
                            kept.withValue { $0.removeAll { $0.id == id } }
                            changes.withValue { $0 += 1 }
                        }.eraseToAnyUnitOfWork()
                    }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "Hunch saved"
                var offMeanwhile = false
                var actual: String?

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
                    try await inspection.inspect { view in
                        try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "editHunch" })[0].tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        let other = view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "editHunch" })[1]
                        offMeanwhile = other.isDisabled()
                        // A tap on a button that is off throws and does nothing.
                        try? other.tap()
                    }
                    try ending.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "hunchKept")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "hunchKept").find(ViewType.Text.self).string()
                    }
                }

                #expect(offMeanwhile)
                #expect(actual == expected)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }
}
