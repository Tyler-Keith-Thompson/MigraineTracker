import Afluent
import AirQualityHistory
import BarometerService
import DependencyInjection
import Foundation
import Generators
import Logging
import Mockable
import MigraineTrackerTestSupport
import PropertyBased
import RESTServiceURLSession
import Sampling
import Testing
import URLMacro

@Suite(.timeLimit(.minutes(1)))
struct HourlyAirQualityPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. An answer of up to
    // three days, each value missing one time in five and otherwise a tenth, as the source writes
    // them, each series left out of the answer one time in ten, read through the real service over a
    // mocked transport.
    @Test("Each hour of the interval is one reading carrying every value of the hour", .tags(.randomized))
    func theAirQualityReadingsMatchANaiveWalkOfTheSeries() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_206_400)
            let hours = generator.integer(in: 0 ... 72)
            let names = [
                "pm2_5", "pm10", "ozone", "nitrogen_dioxide", "us_aqi", "alder_pollen", "birch_pollen", "grass_pollen", "mugwort_pollen",
                "olive_pollen", "ragweed_pollen"
            ]
            var series: [String: [Double?]] = [:]
            for name in names {
                series[name] = (0 ..< hours).map { _ in
                    generator.bernoulli(0.2) ? nil : Double(generator.integer(in: 0 ... 50_000)) / 10
                }
            }
            let interval = DateInterval(
                start: midnight.addingTimeInterval(Double(generator.integer(in: -8 ... 300)) * 900),
                duration: Double(generator.integer(in: 0 ... 300)) * 900
            )
            let leftOut = Set(names.filter { _ in generator.bernoulli(0.1) })
            let times = (0 ..< hours).map { midnight.addingTimeInterval(Double($0) * 3_600) }
            // "2026-12-14T15:00:00" without its seconds, as the source writes an hour.
            let time = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().dateTimeSeparator(.standard)
                .time(includingFractionalSeconds: false)
            var hourly: [String: Any] = ["time": times.map { String($0.formatted(time).dropLast(3)) }]
            for name in names where !leftOut.contains(name) {
                hourly[name] = series[name, default: []].map { $0.map { $0 as Any } ?? NSNull() }
            }
            let units = [
                "time": "iso8601", "pm2_5": "μg/m³", "pm10": "μg/m³", "ozone": "μg/m³", "nitrogen_dioxide": "μg/m³", "us_aqi": "USAQI",
                "alder_pollen": "grains/m³", "birch_pollen": "grains/m³", "grass_pollen": "grains/m³", "mugwort_pollen": "grains/m³",
                "olive_pollen": "grains/m³", "ragweed_pollen": "grains/m³"
            ]
            func value(_ name: String, _ index: Int) -> Double? {
                leftOut.contains(name) ? nil : series[name, default: []][index]
            }
            let expected = (0 ..< hours).compactMap { index -> AirQualityReading? in
                guard interval.start <= times[index], times[index] < interval.end else {
                    return nil
                }
                return AirQualityReading(
                    timestamp: times[index],
                    airQuality: AirQuality(
                        pm25: value("pm2_5", index),
                        pm10: value("pm10", index),
                        ozone: value("ozone", index),
                        nitrogenDioxide: value("nitrogen_dioxide", index),
                        usAirQualityIndex: value("us_aqi", index),
                        alderPollen: value("alder_pollen", index),
                        birchPollen: value("birch_pollen", index),
                        grassPollen: value("grass_pollen", index),
                        mugwortPollen: value("mugwort_pollen", index),
                        olivePollen: value("olive_pollen", index),
                        ragweedPollen: value("ragweed_pollen", index)
                    )
                )
            }
            var actual: [AirQualityReading]?
            await withTestContainer {
                let body = try? JSONSerialization.data(withJSONObject: ["hourly_units": units, "hourly": hourly])
                let transport = MockRESTServiceTransport()
                given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                    data: body ?? Data(),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
                ))
                Container.airQualityHistoryTransport.register { transport }
                Container.RESTService.useProduction()
                Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
                Container.airQualityHistoryService.useProduction()
                let sut = Container.airQualityHistoryService()

                actual = try? await sut.hourlyAirQuality(at: Coordinate(latitude: 39.74, longitude: -104.99), in: interval).execute()
            }

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
