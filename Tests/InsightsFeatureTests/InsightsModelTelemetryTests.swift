import Afluent
import CalendarService
import Clocks
import DependencyInjection
import Foundation
import HealthService
import Hunches
import InMemoryTracing
import Metrics
import MetricsTestKit
import MigraineLog
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SummaryWriting
import Testing
import Tracing
import TrainingSetModule
import WeatherHistory
@testable import InsightsFeature

// Working the insights out, traced and timed into a tracer and metrics factory bound to the test's
// task, where the model's refresh starts. Nothing is logged, so the analysis has nothing to find; the
// stages run all the same.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsModelTelemetryTests {
    @Test func workingOutTheInsightsIsASpanAndATimerForEachOfItsStages() async {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        await withTracer(tracer) {
            await withMetricsFactory(metrics) {
                await withTestContainer {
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
                    let hunchStore = MockHunchStore()
                    given(hunchStore).revision.willReturn(0)
                    given(hunchStore).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                    Container.hunchStore.register { hunchStore }
                    let sut = Container.insightsModel()

                    _ = await sut.caughtUp(locale: Locale(identifier: "en_US"))
                }
            }
        }

        let names = Set(tracer.finishedSpans.map(\.operationName))
        let timed = Set(metrics.timers(label: "stage.duration").flatMap { $0.dimensions.filter { $0.0 == "stage" }.map(\.1) })
        let expected: Set<String> = [
            "Working out the insights",
            "Reading the log for the insights",
            "Reading the history for the insights",
            "Analysing every kind and hunch",
            "Writing the summaries"
        ]
        #expect(expected.isSubset(of: names))
        #expect(names == timed)
        #expect(metrics.counters(label: "stage.failures").isEmpty)
    }
}
