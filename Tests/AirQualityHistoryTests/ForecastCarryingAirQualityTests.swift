import AirQualityHistory
import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

// 1_797_206_400 is 2026-12-14T00:00Z.
@Suite(.timeLimit(.minutes(1)))
struct ForecastCarryingAirQualityTests {
    @Test func eachForecastHourCarriesTheAirOfItsHour() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let forecast = [1_012.0, 1_011.0].enumerated().map { hour, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .forecast,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(temperature: Measurement(value: 4, unit: .celsius)),
                elevation: Measurement(value: 1_597, unit: .meters),
                retrievedAt: midnight - 600
            )
        }
        let air = [
            AirQualityReading(timestamp: midnight + 3_600, airQuality: AirQuality(usAirQualityIndex: 64)),
            AirQualityReading(timestamp: midnight, airQuality: AirQuality(usAirQualityIndex: 42))
        ]
        let expected = [
            PressureReading(
                pressure: Measurement(value: 1_012.0, unit: .hectopascals),
                timestamp: midnight,
                source: .forecast,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(temperature: Measurement(value: 4, unit: .celsius)),
                airQuality: AirQuality(usAirQualityIndex: 42),
                elevation: Measurement(value: 1_597, unit: .meters),
                retrievedAt: midnight - 600
            ),
            PressureReading(
                pressure: Measurement(value: 1_011.0, unit: .hectopascals),
                timestamp: midnight + 3_600,
                source: .forecast,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(temperature: Measurement(value: 4, unit: .celsius)),
                airQuality: AirQuality(usAirQualityIndex: 64),
                elevation: Measurement(value: 1_597, unit: .meters),
                retrievedAt: midnight - 600
            )
        ]

        let actual = forecast.carrying(airQuality: air)

        #expect(actual == expected)
    }

    @Test func aForecastHourWithoutAirComesBackAsItWas() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let forecast = [
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: midnight + 5 * 3_600, source: .forecast)
        ]
        let air = [AirQualityReading(timestamp: midnight, airQuality: AirQuality(usAirQualityIndex: 42))]
        let expected = forecast

        let actual = forecast.carrying(airQuality: air)

        #expect(actual == expected)
    }

    @Test func readingsOfOtherSourcesComeBackAsTheyWere() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let readings = [
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: midnight, source: .weather),
            PressureReading(pressure: Measurement(value: 1_011.0, unit: .hectopascals), timestamp: midnight, source: .barometer)
        ]
        let air = [AirQualityReading(timestamp: midnight, airQuality: AirQuality(usAirQualityIndex: 42))]
        let expected = readings

        let actual = readings.carrying(airQuality: air)

        #expect(actual == expected)
    }

    // A reading at 00:59:59 is in the hour from 00:00; one at 01:00 is the next hour's.
    @Test func aReadingCarriesTheAirOfTheGMTHourItFallsIn() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let forecast = [
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: midnight + 3_599, source: .forecast),
            PressureReading(pressure: Measurement(value: 1_011.0, unit: .hectopascals), timestamp: midnight + 3_600, source: .forecast)
        ]
        let air = [
            AirQualityReading(timestamp: midnight, airQuality: AirQuality(usAirQualityIndex: 42)),
            AirQualityReading(timestamp: midnight + 3_600, airQuality: AirQuality(usAirQualityIndex: 64))
        ]
        let expected: [AirQuality?] = [AirQuality(usAirQualityIndex: 42), AirQuality(usAirQualityIndex: 64)]

        let actual = forecast.carrying(airQuality: air).map(\.airQuality)

        #expect(actual == expected)
    }

    @Test func ofTwoAirReadingsForOneHourTheFirstCounts() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let forecast = [PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: midnight, source: .forecast)]
        let air = [
            AirQualityReading(timestamp: midnight, airQuality: AirQuality(usAirQualityIndex: 42)),
            AirQualityReading(timestamp: midnight, airQuality: AirQuality(usAirQualityIndex: 64))
        ]
        let expected: [AirQuality?] = [AirQuality(usAirQualityIndex: 42)]

        let actual = forecast.carrying(airQuality: air).map(\.airQuality)

        #expect(actual == expected)
    }

    @Test func noReadingsGiveNone() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let readings: [PressureReading] = []
        let air = [AirQualityReading(timestamp: midnight, airQuality: AirQuality(usAirQualityIndex: 42))]

        let actual = readings.carrying(airQuality: air)

        #expect(actual.isEmpty)
    }

    @Test func noAirLeavesEveryReadingAsItWas() {
        let midnight = Date(timeIntervalSince1970: 1_797_206_400)
        let forecast = [PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: midnight, source: .forecast)]
        let air: [AirQualityReading] = []
        let expected = forecast

        let actual = forecast.carrying(airQuality: air)

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Readings fall
    // on quarter hours over a day, of every source; the air on whole hours, some twice.
    @Test("Any readings and air carry what a naive reference gives", .tags(.randomized))
    func anyReadingsMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_206_400)
            let sources: [PressureSource] = [.forecast, .forecast, .weather, .barometer]
            let readings = (0 ..< generator.integer(in: 0 ... 20)).map { _ in
                PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 1_000 ... 1_020)), unit: .hectopascals),
                    timestamp: midnight + Double(generator.integer(in: 0 ... 96)) * 900,
                    source: sources[generator.integer(in: 0 ... sources.count - 1)]
                )
            }
            let air = (0 ..< generator.integer(in: 0 ... 30)).map { _ in
                AirQualityReading(
                    timestamp: midnight + Double(generator.integer(in: 0 ... 24)) * 3_600,
                    airQuality: AirQuality(usAirQualityIndex: Double(generator.integer(in: 0 ... 300)))
                )
            }
            let expected = readings.map { reading in
                guard reading.source == .forecast,
                      let match = air.first(where: { reading.timestamp >= $0.timestamp && reading.timestamp < $0.timestamp + 3_600 }) else {
                    return reading.airQuality
                }
                return match.airQuality
            }

            let actual = readings.carrying(airQuality: air)

            #expect(actual.map(\.airQuality) == expected, "seed \(seed)")
            #expect(actual.map(\.timestamp) == readings.map(\.timestamp), "seed \(seed)")
            #expect(actual.map(\.source) == readings.map(\.source), "seed \(seed)")
        }
    }
}
