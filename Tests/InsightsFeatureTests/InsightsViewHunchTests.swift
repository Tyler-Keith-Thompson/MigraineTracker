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
// The hunches' section, through the screen: the store and the notification's preference are mocks
// the test sets, the analysis the real one over an empty log and history, in inches of mercury and
// Fahrenheit. The screen works the insights out after it appears, so each test waits for the
// section's button first.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsViewHunchTests {
    // The owner's hunch typed in inches of mercury and Fahrenheit through the builder: the pressure at
    // 29.6 or lower, a second condition (the temperature's 24-hour change, falling) at 20, and a third
    // picked as the humidity rising 20 over 24 hours; kept in hectopascals and Celsius, about migraines,
    // the one kind logged, and shown as a card once kept.
    @Test func aHunchWrittenInThePersonsUnitsIsKeptInTheHunchsOwn() async throws {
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
                Container.announcementService.useProduction()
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
                let kept = LockIsolated([Hunch]())
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willProduce { kept.value.count }
                given(hunchStore).hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                given(hunchStore).keep(.any).willProduce { hunch in
                    DeferredTask { kept.withValue { $0.append(hunch) } }.eraseToAnyUnitOfWork()
                }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expectedPressure = Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                let expectedTemperature = 20.0 * 5 / 9
                let expectedCard = "Pressure 29.6\u{00A0}inHg or lower · temperature down 20\u{00A0}°F over 24\u{00A0}h · "
                    + "humidity up 20\u{00A0}pts over 24\u{00A0}h"
                var actualCard: String?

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
                        try view.find(viewWithAccessibilityIdentifier: "checkAHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "threshold1").textField().setInput("29.6")
                        try view.find(viewWithAccessibilityIdentifier: "addCondition").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "threshold2").textField().setInput("20")
                        try view.find(viewWithAccessibilityIdentifier: "addCondition").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "series3-Humidity").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "measure3-24-hour change").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "direction3-Rising").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "threshold3").textField().setInput("20")
                        try view.find(viewWithAccessibilityIdentifier: "saveHunch").find(ViewType.Button.self).tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedCard) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualCard = try view.find(text: expectedCard).string()
                    }
                }
                let actual = try #require(kept.value.first)

                #expect(kept.value.count == 1)
                #expect(actual.kinds == .only(PainKind.migraine.category))
                #expect(actual.conditions.map(\.series) == [.weatherPressure, .temperature, .relativeHumidity])
                #expect(actual.conditions.map(\.measure) == [.level, .twentyFourHourChange, .twentyFourHourChange])
                #expect(actual.conditions.map(\.direction) == [.atOrBelow, .atOrBelow, .atOrAbove])
                #expect(abs(actual.conditions[0].threshold - expectedPressure) < 1e-9)
                #expect(abs(actual.conditions[1].threshold - expectedTemperature) < 1e-9)
                #expect(actual.conditions[2].threshold == 20)
                #expect(actualCard == expectedCard)
            }
        }
    }

    // A threshold that isn't a number keeps nothing, and says which condition, in words.
    @Test func aThresholdThatIsntANumberSaysSoAndKeepsNothing() async throws {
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
                Container.announcementService.useProduction()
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
                let kept = LockIsolated([Hunch]())
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willProduce { kept.value.count }
                given(hunchStore).hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                given(hunchStore).keep(.any).willProduce { hunch in
                    DeferredTask { kept.withValue { $0.append(hunch) } }.eraseToAnyUnitOfWork()
                }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "Condition 1 needs a number."
                var actual: String?
                var builderOpen: Bool?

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
                        try view.find(viewWithAccessibilityIdentifier: "checkAHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "threshold1").textField().setInput("low")
                        try view.find(viewWithAccessibilityIdentifier: "saveHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "hunchProblem").text().string()
                        builderOpen = (try? view.find(viewWithAccessibilityIdentifier: "hunchBuilder")) != nil
                    }
                }

                #expect(actual == expected)
                #expect(builderOpen == true)
                verify(hunchStore).keep(.any).called(.never)
            }
        }
    }

    // Each step of + adds 0.05 inHg to the pressure, starting from 29.8; − takes it away.
    @Test func theStepButtonsMoveTheThresholdInThePersonsUnit() async throws {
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
                Container.announcementService.useProduction()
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
                let kept = LockIsolated([Hunch]())
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willProduce { kept.value.count }
                given(hunchStore).hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                given(hunchStore).keep(.any).willProduce { hunch in
                    DeferredTask { kept.withValue { $0.append(hunch) } }.eraseToAnyUnitOfWork()
                }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expectedStart = "29.8"
                let expectedRaised = "29.85"
                let expectedLowered = "29.75"
                var actualStart: String?
                var actualRaised: String?
                var actualLowered: String?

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
                        try view.find(viewWithAccessibilityIdentifier: "checkAHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        actualStart = try view.find(viewWithAccessibilityIdentifier: "threshold1").textField().input()
                        try view.find(viewWithAccessibilityIdentifier: "raise1").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        actualRaised = try view.find(viewWithAccessibilityIdentifier: "threshold1").textField().input()
                        try view.find(viewWithAccessibilityIdentifier: "lower1").find(ViewType.Button.self).tap()
                        try view.find(viewWithAccessibilityIdentifier: "lower1").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        actualLowered = try view.find(viewWithAccessibilityIdentifier: "threshold1").textField().input()
                    }
                }

                #expect(actualStart == expectedStart)
                #expect(actualRaised == expectedRaised)
                #expect(actualLowered == expectedLowered)
            }
        }
    }

    // Delete asks once; "Delete it" removes the hunch from the store and its card from the screen.
    @Test func deletingAHunchAsksThenRemovesItAndItsCard() async throws {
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
                Container.announcementService.useProduction()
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
                let kept = LockIsolated([owners])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willProduce { kept.value.count }
                given(hunchStore).hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                given(hunchStore).remove(.any).willProduce { id in
                    DeferredTask { kept.withValue { $0.removeAll { $0.id == id } } }.eraseToAnyUnitOfWork()
                }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let card = "Pressure 29.6\u{00A0}inHg or lower · temperature down 20\u{00A0}°F over 24\u{00A0}h · "
                    + "humidity up 20\u{00A0}pts over 24\u{00A0}h"
                var asked: Bool?
                var cardGone: Bool?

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
                        try view.find(viewWithAccessibilityIdentifier: "deleteHunch").find(ViewType.Button.self).tap()
                    }
                    try await inspection.inspect { view in
                        asked = (try? view.find(text: "Delete this hunch?")) != nil
                        try view.find(viewWithAccessibilityIdentifier: "confirmDeleteHunch").find(ViewType.Button.self).tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: card) }) == nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        cardGone = (try? view.find(text: card)) == nil
                    }
                }

                #expect(asked == true)
                #expect(cardGone == true)
                #expect(kept.value.isEmpty)
                verify(hunchStore).remove(.value(owners.id)).called(.once)
            }
        }
    }

    // A hunch kept shows its card in short lines: the conditions in the person's units, and, with no
    // migraine logged and no weather kept, nothing to count, no hour held and no forecast to read.
    @Test func aKeptHunchShowsItsCardInShortLines() async throws {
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
                Container.announcementService.useProduction()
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
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = [
                    "Pressure 29.6\u{00A0}inHg or lower · temperature down 20\u{00A0}°F over 24\u{00A0}h · "
                        + "humidity up 20\u{00A0}pts over 24\u{00A0}h",
                    "No migraines with these readings to check it against yet.",
                    "Hasn't held yet",
                    "Forecast: not available",
                    "How sure: too early to tell"
                ]
                var actual: [String] = []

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
                        actual = try expected.map { try view.find(text: $0).string() }
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    // The switch turns the notification on, asks to allow notifications, and says it is on once they
    // are.
    @Test func turningOnTheSwitchAsksForNotificationsAndSaysItIsOn() async throws {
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
                Container.announcementService.useProduction()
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
                given(hunchPreference).turnOn().willProduce { DeferredTask { NotificationPermission.allowed }.eraseToAnyUnitOfWork() }
                Container.hunchNotificationPreference.register { hunchPreference }
                let expectedOff = "Off."
                let expectedOn = "On. Once a day at most for each hunch, when it holds now or in the next 12 hours."
                var actualOff: String?
                var actualOn: String?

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
                        actualOff = try view.find(viewWithAccessibilityIdentifier: "hunchAlertStatus").text().string()
                        try view.find(viewWithAccessibilityIdentifier: "hunchAlertSwitch").find(ViewType.Toggle.self).tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedOn) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualOn = try view.find(viewWithAccessibilityIdentifier: "hunchAlertStatus").text().string()
                    }
                }

                #expect(actualOff == expectedOff)
                #expect(actualOn == expectedOn)
                verify(hunchPreference).turnOn().called(.once)
            }
        }
    }
}
