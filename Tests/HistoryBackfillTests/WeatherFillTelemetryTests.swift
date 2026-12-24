import Afluent
import AirQualityHistory
import BarometerService
import DependencyInjection
import Foundation
import HistoryBackfill
import InMemoryTracing
import LocationService
import Metrics
import MetricsTestKit
import Mockable
import PressureHistory
import Telemetry
import Testing
import Tracing
import WeatherHistory

// The real fill and history store (in memory), over a mocked location service and mocked weather and
// air quality sources, traced and timed into a tracer and metrics factory bound to the test's task.
// `now` is 2026-12-16T15:20Z (1_797_434_400); 13:00 that day is 1_797_426_000.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillTelemetryTests {
    @Test func aFillIsASpanWithItsWeatherAndAirRequestsUnderItEachTimedAndAnAirFailureCountedByItsCase() async throws {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        try await withTracer(tracer) {
            try await withMetricsFactory(metrics) {
                try await withTestContainer {
                    let now = Date(timeIntervalSince1970: 1_797_434_400)
                    let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
                    let locationService = MockLocationService()
                    given(locationService).lastKnownLocation().willProduce {
                        DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(
                            latitude: 39.74,
                            longitude: -104.99
                        ) }.eraseToAnyUnitOfWork()
                    }
                    Container.locationService.register { locationService }
                    let weatherHistory = MockWeatherHistoryService()
                    given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                        DeferredTask { [PressureReading(
                            pressure: Measurement(value: 1013.2, unit: .hectopascals),
                            timestamp: thirteen,
                            source: .weather,
                            conditions: WeatherConditions()
                        )] }.eraseToAnyUnitOfWork()
                    }
                    Container.weatherHistoryService.register { weatherHistory }
                    let airQualityHistory = MockAirQualityHistoryService()
                    given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                        DeferredTask<[AirQualityReading]> { throw AirQualityHistoryError.unavailable }.eraseToAnyUnitOfWork()
                    }
                    Container.airQualityHistoryService.register { airQualityHistory }
                    Container.pressureHistoryStore.useProduction()
                    Container.storedWeatherReadings.useProduction()
                    Container.weatherFill.useProduction()
                    let sut = Container.weatherFill()

                    _ = try await sut.fill(until: now).execute()
                }
            }
        }

        let spans = tracer.finishedSpans
        let fill = try #require(spans.first { $0.operationName == "Filling the weather" })
        let weather = try #require(spans.first { $0.operationName == "Requesting the weather" })
        let air = try #require(spans.first { $0.operationName == "Requesting the air quality" })
        let airFailures = metrics.counters(
            label: "stage.failures",
            dimensions: [("stage", "Requesting the air quality"), ("error.case", "AirQualityHistoryError.unavailable")]
        )
        let timed = Set(metrics.timers(label: "stage.duration").flatMap { $0.dimensions.filter { $0.0 == "stage" }.map(\.1) })
        #expect(spans.count == 3)
        #expect(fill.attributes.get("outcome") == .string("success"))
        #expect(weather.parentSpanID == fill.spanID)
        #expect(air.parentSpanID == fill.spanID)
        #expect(air.attributes.get("outcome") == .string("success"))
        #expect(airFailures.map(\.totalValue) == [1])
        #expect(metrics.counters(label: "stage.failures").count == 1)
        #expect(timed == ["Filling the weather", "Requesting the weather", "Requesting the air quality"])
    }

    @Test func aFillTheWeatherFailsIsAFailedSpanAndCountsTheFailureByItsCase() async throws {
        let tracer = InMemoryTracer()
        let metrics = TestMetrics()
        await withTracer(tracer) {
            await withMetricsFactory(metrics) {
                await withTestContainer {
                    let now = Date(timeIntervalSince1970: 1_797_434_400)
                    let locationService = MockLocationService()
                    given(locationService).lastKnownLocation().willProduce {
                        DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(
                            latitude: 39.74,
                            longitude: -104.99
                        ) }.eraseToAnyUnitOfWork()
                    }
                    Container.locationService.register { locationService }
                    let weatherHistory = MockWeatherHistoryService()
                    given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                        DeferredTask<[PressureReading]> { throw WeatherHistoryError.rejected }.eraseToAnyUnitOfWork()
                    }
                    Container.weatherHistoryService.register { weatherHistory }
                    let airQualityHistory = MockAirQualityHistoryService()
                    given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                        DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
                    }
                    Container.airQualityHistoryService.register { airQualityHistory }
                    Container.pressureHistoryStore.useProduction()
                    Container.storedWeatherReadings.useProduction()
                    Container.weatherFill.useProduction()
                    let sut = Container.weatherFill()

                    _ = try? await sut.fill(until: now).execute()
                }
            }
        }

        let fill = try #require(tracer.finishedSpans.first { $0.operationName == "Filling the weather" })
        let fillFailures = metrics.counters(
            label: "stage.failures",
            dimensions: [("stage", "Filling the weather"), ("error.case", "WeatherHistoryError.rejected")]
        )
        let weatherFailures = metrics.counters(
            label: "stage.failures",
            dimensions: [("stage", "Requesting the weather"), ("error.case", "WeatherHistoryError.rejected")]
        )
        #expect(fill.attributes.get("outcome") == .string("failure"))
        #expect(fill.attributes.get("error.case") == .string("WeatherHistoryError.rejected"))
        #expect(fillFailures.map(\.totalValue) == [1])
        #expect(weatherFailures.map(\.totalValue) == [1])
    }
}
