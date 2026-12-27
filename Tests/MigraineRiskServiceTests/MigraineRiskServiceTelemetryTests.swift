import Afluent
import AfluentTesting
import BarometerService
import CalendarService
import Clocks
import DependencyInjection
import Foundation
import HealthService
import Hunches
import InMemoryTracing
import LocalNotificationsModule
import LocationService
import Metrics
import MetricsTestKit
import MigraineLog
import MigrainePrediction
import Mockable
import PressureHistory
import PressureUnits
import Testing
import Tracing
import TrainingSetModule
import WatchMovement
import WeatherHistory
@testable import MigraineRiskService

// The risk's stages, traced and timed into a tracer and metrics factory bound to the test's task,
// where the service is made, as its work runs in a queue made with it. The test keeps a model fitted
// for this hour, as MigraineRiskServiceForecastTests' do, and its forecast never answers, so the
// read times out after ten seconds on the risk's clock. The history holds one reading, at midnight,
// 20 minutes before now.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceTelemetryTests {
    @Test func eachStageOfTheRiskIsASpanAndATimerAndAForecastThatTimesOutIsCountedAsATimeout() async throws {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        try await withTracer(tracer) {
            try await withMetricsFactory(metrics) {
                try await withTestContainer {
                    Container.migraineRiskService.useProduction()
                    Container.movementHourStore.useProduction()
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
                    Container.quietHoursPreference.register {
                        let noQuietHours = MockQuietHoursPreference()
                        given(noQuietHours).quietHours.willReturn(QuietHours.none)
                        return noQuietHours
                    }
                    Container.pressureUnitPreference.register { MockPressureUnitPreference() }
                    Container.temperatureUnitPreference.register { MockTemperatureUnitPreference() }
                    let waitClock = TestClock()
                    Container.migraineRiskClock.register { AnyClock(waitClock) }
                    let midnight = Date(timeIntervalSince1970: 1_797_379_200)
                    let now = midnight.addingTimeInterval(20 * 60)
                    let lastPlace = MockLocationService()
                    given(lastPlace).lastKnownLocation().willProduce {
                        DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
                    }
                    Container.locationService.register { lastPlace }
                    let forecastService = MockWeatherForecastService()
                    let forecastAsked = SingleValueSubject<Void>()
                    given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                        DeferredTask { () async throws -> WeatherForecast in
                            try? forecastAsked.send()
                            // Never sent: the forecast never answers, until the timeout cancels it.
                            return try await SingleValueSubject<WeatherForecast>().execute()
                        }.eraseToAnyUnitOfWork()
                    }
                    Container.weatherForecastService.register { forecastService }
                    let matchPreference = MockMatchNotificationPreference()
                    given(matchPreference).isOn.willReturn(false)
                    Container.matchNotificationPreference.register { matchPreference }
                    Container.hunchNotificationPreference.register {
                        let off = MockHunchNotificationPreference()
                        given(off).isOn.willReturn(false)
                        return off
                    }
                    Container.hunchStore.register { MockHunchStore() }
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
                    var gregorian = Calendar(identifier: .gregorian)
                    gregorian.timeZone = .gmt
                    gregorian.locale = Locale(identifier: "en_GB")
                    let gmt = gregorian
                    Container.migraineRiskCalendar.register { gmt }
                    Container.migraineLogStore.useProduction()
                    for day in 1 ... 6 {
                        let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600)
                        try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                    }
                    var weights = [Double](repeating: 0.1, count: 45)
                    weights[44] = -2
                    let model = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                        "means": [Double](repeating: 0, count: 215),
                        "deviations": [Double](repeating: 1, count: 215),
                        "varies": (0 ..< 430).map { $0 % 215 < 22 },
                        "weights": weights,
                        "precision": (0 ..< 45).flatMap { row in (0 ... row).map { $0 == row ? 100.0 : 0 } },
                        "usualProbability": 0.1
                    ] as [String: Any]))
                    let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
                    let history = MockPressureHistoryStore()
                    given(history).revision.willReturn(0)
                    given(history).entries(in: .any).willProduce { _ in
                        DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork()
                    }
                    Container.pressureHistoryStore.register { history }
                    let kept = StoredMigraineModel(
                        predictor: .bayesianLogisticRegression(model),
                        trainedThrough: midnight.addingTimeInterval(-24 * 3_600),
                        migrainesLogged: 6,
                        alert: HighRiskAlert(lastLevel: .low, lastSent: nil)
                    )
                    let store = MockMigraineModelStore()
                    given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
                    given(store).models().willProduce { DeferredTask { [PainKind.migraine.category: kept] }.eraseToAnyUnitOfWork() }
                    given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                    Container.migraineModelStore.register { store }
                    let clock = MockWallClock()
                    given(clock).now.willReturn(now)
                    Container.migraineLogClock.register { clock }
                    let notifications = MockLocalNotifications()
                    given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
                    Container.localNotifications.register { notifications }
                    let hours = midnight.addingTimeInterval(-3 * 3_600 + 20 * 60) ..< now.addingTimeInterval(1)
                    let features = try #require(try TrainingSet(entries: readings.map(PressureHistoryEntry.reading), migraineStarts: [], hours: hours)
                        .examples.last?.features)
                    let expected = RiskAssessment.risk(model.risk(of: features, migrainesLogged: 6))

                    let sut = Container.migraineRiskService()
                    let risk = Task { try await sut.assessment().execute() }
                    try await forecastAsked.execute()
                    try await wait(until: (try? await waitClock.checkSuspension()) == nil, timeout: .seconds(30))
                    await waitClock.advance(by: .seconds(10))
                    #expect(try await risk.value.assessment(of: PainKind.migraine.category) == expected)
                }
            }
        }

        let names = Set(tracer.finishedSpans.map(\.operationName))
        let timed = Set(metrics.timers(label: "stage.duration").flatMap { $0.dimensions.filter { $0.0 == "stage" }.map(\.1) })
        let forecast = try #require(tracer.finishedSpans.first { $0.operationName == "Reading the forecast for the risk" })
        let timeouts = metrics.counters(
            label: "stage.failures",
            dimensions: [("stage", "Reading the forecast for the risk"), ("error.case", "TimeoutError.timedOut")]
        )
        let expectedStages: Set<String> = [
            "Working out the risk",
            "Reading the stored models",
            "Reading the log for the risk",
            "Reading the recent hours, the forecast and their example",
            "Reading the forecast for the risk",
            "Assessing the risk"
        ]
        #expect(expectedStages.isSubset(of: names))
        #expect(names == timed)
        #expect(forecast.attributes.get("outcome") == .string("failure"))
        #expect(timeouts.map(\.totalValue) == [1])
    }
}
