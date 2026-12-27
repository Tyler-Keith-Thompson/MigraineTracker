import Afluent
import AfluentTesting
import CalendarService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import Hunches
import MigraineLog
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SummaryWriting
import Testing
import TrainingSetModule
import WeatherHistory
@testable import InsightsFeature

// The hunches' writes through the model the section asks: the store's write waits for the test, which
// cancels the caller, as leaving the tab cancels the section's task, before letting it end. See
// InsightsViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsModelHunchWriteTests {
    @Test func cancellingTheCallerStillKeepsTheHunch() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let started = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let kept = LockIsolated([Hunch]())
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willProduce { kept.value.count }
                given(hunchStore).hunches().willProduce { DeferredTask { kept.value }.eraseToAnyUnitOfWork() }
                given(hunchStore).keep(.any).willProduce { hunch in
                    DeferredTask {
                        try? started.send()
                        try await release.execute()
                        kept.withValue { $0.append(hunch) }
                    }.eraseToAnyUnitOfWork()
                }
                Container.hunchStore.register { hunchStore }
                let expected = [hunch]
                let sut = Container.insightsModel()

                let caller = Task { await sut.keep(hunch, locale: Locale(identifier: "en_US")) }
                try await started.execute()
                caller.cancel()
                try? release.send()
                let actualKept = await caller.value

                #expect(actualKept == .done)
                #expect(kept.value == expected)
            }
        }
    }

    @Test func cancellingTheCallerStillRemovesTheHunch() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let started = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let removed = LockIsolated([UUID]())
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willProduce { removed.value.count }
                given(hunchStore).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                given(hunchStore).remove(.any).willProduce { id in
                    DeferredTask {
                        try? started.send()
                        try await release.execute()
                        removed.withValue { $0.append(id) }
                    }.eraseToAnyUnitOfWork()
                }
                Container.hunchStore.register { hunchStore }
                let expected = [hunch.id]
                let sut = Container.insightsModel()

                let caller = Task { await sut.remove(hunch.id, locale: Locale(identifier: "en_US")) }
                try await started.execute()
                caller.cancel()
                try? release.send()
                let actualRemoved = await caller.value

                #expect(actualRemoved == .done)
                #expect(removed.value == expected)
            }
        }
    }
}
