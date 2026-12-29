import Afluent
import AfluentTesting
import AirQualityHistory
import BarometerService
import Clocks
import Foundation
import InMemoryTracing
import Metrics
import MetricsTestKit
import Mockable
import Testing
import Tracing
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// History's forecast reads, traced and timed into a tracer and metrics factory bound to the test's
// task, over mocked forecast services and a TestClock the test moves past the timeout.
// 1_797_465_600 is 2026-12-17T00:00Z.
@Suite(.timeLimit(.minutes(1)))
struct HistoryForecastTelemetryTests {
    @Test func aForecastReadIsASpanAndATimerAndOneThatTimesOutIsCountedAsATimeout() async throws {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        let clock = TestClock<Duration>()
        let forecastService = MockWeatherForecastService()
        given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
            // Never sent: the forecast never answers, until the timeout cancels it.
            DeferredTask { try await SingleValueSubject<WeatherForecast>().execute() }.eraseToAnyUnitOfWork()
        }
        let place = BarometerService::Coordinate(latitude: 51.51, longitude: -0.13)
        let now = Date(timeIntervalSince1970: 1_797_465_600)

        let actual = try await withTracer(tracer) {
            try await withMetricsFactory(metrics) {
                let reading = Task {
                    await HistoryForecast.readings(at: place, from: now, service: forecastService, clock: AnyClock(clock))
                }
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
                await clock.advance(by: HistoryForecast.timeout)
                return await reading.value
            }
        }

        let span = try #require(tracer.finishedSpans.first)
        let timers = metrics.timers(label: "stage.duration", dimensions: [("stage", "Reading the forecast for History")])
        let timeouts = metrics.counters(
            label: "stage.failures",
            dimensions: [("stage", "Reading the forecast for History"), ("error.case", "TimeoutError.timedOut")]
        )
        #expect(actual.isEmpty)
        #expect(span.operationName == "Reading the forecast for History")
        #expect(span.attributes.get("outcome") == .string("failure"))
        #expect(timers.first?.values == [10_000_000_000])
        #expect(timeouts.map(\.totalValue) == [1])
    }

    @Test func anAirQualityForecastReadIsASpanAndATimerOfItsOwn() async throws {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        let now = Date(timeIntervalSince1970: 1_797_465_600)
        let expected = [AirQualityReading(timestamp: now, airQuality: AirQuality(usAirQualityIndex: 42))]
        let airService = MockAirQualityForecastService()
        given(airService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
            DeferredTask { expected }.eraseToAnyUnitOfWork()
        }
        let place = BarometerService::Coordinate(latitude: 51.51, longitude: -0.13)

        let actual = await withTracer(tracer) {
            await withMetricsFactory(metrics) {
                await HistoryForecast.airQuality(at: place, from: now, service: airService, clock: AnyClock(TestClock<Duration>()))
            }
        }

        let span = try #require(tracer.finishedSpans.first)
        #expect(actual == expected)
        #expect(span.operationName == "Reading the air quality forecast for History")
        #expect(span.attributes.get("outcome") == .string("success"))
        #expect(metrics.timers(label: "stage.duration", dimensions: [("stage", "Reading the air quality forecast for History")]).count == 1)
        #expect(metrics.counters(label: "stage.failures").isEmpty)
    }
}
