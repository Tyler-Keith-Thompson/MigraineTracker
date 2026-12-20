import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
@testable import TrainingSetModule

// An hour the weather source answered for twice: its estimate while the hour was in progress, then
// its settled reading after it ended. The settled reading gives the hour's pressure, conditions and
// air, whichever is higher. Timestamps count from 2026-12-16 00:00 UTC (1_797_379_200), a whole
// hour since 1970; pressures are in quarters of a hectopascal, so every change is exact in a double.
@Suite(.timeLimit(.minutes(1)))
struct TrainingSetSupersededTests {
    // 00:00 and 03:00 held once; 03:00's estimate, retrieved at 03:20, is 1_016.0 hPa at 10 °C and
    // AQI 40, and its settled reading, retrieved at 04:05, higher or lower, at 12 °C and AQI 55.
    @Test(arguments: [1_018.25, 1_013.5])
    func anHoursSettledReadingGivesItsFeaturesOverTheEstimateWhateverTheirPressures(settledHectopascals: Double) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let three = midnight.addingTimeInterval(3 * 3_600)
        func reading(_ hectopascals: Double, at date: Date, celsius: Double, index: Double, retrievedAt: Date?) -> PressureHistoryEntry {
            .reading(PressureReading(
                pressure: Measurement(value: hectopascals, unit: .hectopascals),
                timestamp: date,
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: celsius, unit: .celsius)),
                airQuality: AirQuality(usAirQualityIndex: index),
                retrievedAt: retrievedAt
            ))
        }
        let entries = [
            reading(1_015.0, at: midnight, celsius: 8, index: 30, retrievedAt: nil),
            reading(1_016.0, at: three, celsius: 10, index: 40, retrievedAt: three.addingTimeInterval(20 * 60)),
            reading(settledHectopascals, at: three, celsius: 12, index: 55, retrievedAt: three.addingTimeInterval(65 * 60))
        ]
        let expectedLevel = settledHectopascals
        let expectedThreeHourChange = settledHectopascals - 1_015.0
        let expectedTemperatureChange = 4.0
        let expectedIndex = 55.0

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: three ..< three.addingTimeInterval(1))
        let actual = try #require(sut.examples.first?.features)

        #expect(sut.examples.count == 1)
        #expect(actual.weather.level == expectedLevel)
        #expect(actual.weather.threeHourChange == expectedThreeHourChange)
        #expect(actual.conditions.temperature?.threeHourChange == expectedTemperatureChange)
        #expect(actual.airQuality.usAirQualityIndex?.level == expectedIndex)
    }

    // While 03:00 is held by estimates alone, the latest one counts: 03:20's and 03:40's.
    @Test func ofTwoEstimatesTheLaterGivesTheHoursPressure() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let three = midnight.addingTimeInterval(3 * 3_600)
        let entries = [(1_013.0, 20.0), (1_017.5, 40.0)].map { hectopascals, minutes in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: hectopascals, unit: .hectopascals),
                timestamp: three,
                source: .weather,
                retrievedAt: three.addingTimeInterval(minutes * 60)
            ))
        }
        let expected = 1_017.5

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: three ..< three.addingTimeInterval(1))
        let actual = sut.examples.first?.features.weather.level

        #expect(actual == expected)
    }

    // Metamorphic: estimates of an hour that a settled reading of the same hour supersedes, at any
    // pressure, with any conditions and air, add nothing to any example.
    @Test("Estimates a settled reading supersedes leave every example as it was", .tags(.randomized))
    func supersededEstimatesChangeNoExample() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let hours = (0 ..< 48).filter { _ in generator.bernoulli(0.7) }
            let settled = hours.map { hour in
                let date = midnight.addingTimeInterval(Double(hour) * 3_600)
                return PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 4_040 ... 4_120)) / 4, unit: .hectopascals),
                    timestamp: date,
                    source: .weather,
                    location: Coordinate(latitude: 39.74, longitude: -104.99),
                    conditions: WeatherConditions(relativeHumidity: Double(generator.integer(in: 0 ... 100))),
                    airQuality: AirQuality(usAirQualityIndex: Double(generator.integer(in: 0 ... 300))),
                    retrievedAt: generator.bernoulli(0.3) ? nil : date.addingTimeInterval(Double(generator.integer(in: 3_600 ... 7_200)))
                )
            }
            let estimates = settled.filter { _ in generator.bernoulli(0.5) }.map { reading in
                PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 4_040 ... 4_120)) / 4, unit: .hectopascals),
                    timestamp: reading.timestamp,
                    source: .weather,
                    location: Coordinate(latitude: Double(generator.integer(in: -80 ... 80)), longitude: 0),
                    conditions: WeatherConditions(relativeHumidity: Double(generator.integer(in: 0 ... 100))),
                    airQuality: AirQuality(usAirQualityIndex: Double(generator.integer(in: 0 ... 300))),
                    elevation: Measurement(value: Double(generator.integer(in: 0 ... 3_000)), unit: .meters),
                    retrievedAt: reading.timestamp.addingTimeInterval(Double(generator.integer(in: 0 ... 3_599)))
                )
            }
            // The estimates first, so taking the first reading of a moment would take them.
            let withEstimates = (estimates + settled).map(PressureHistoryEntry.reading)
            let range = midnight.addingTimeInterval(24 * 3_600) ..< midnight.addingTimeInterval(48 * 3_600)
            let expected = try? TrainingSet(entries: settled.map(PressureHistoryEntry.reading), migraineStarts: [], hours: range)

            let actual = try? TrainingSet(entries: withEstimates, migraineStarts: [], hours: range)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
