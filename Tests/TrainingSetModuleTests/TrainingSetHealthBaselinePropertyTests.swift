// Property tests against a naive reference: each baseline by a scan of every sample for each of the
// 30 days, the days sorted and the middle read. Each test is self-contained; see
// TrainingSetHealthBaselineTests.swift for the hand-worked cases.

import BarometerService
import Foundation
import Generators
import HealthService
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
import TrainingSetModule

@Suite
struct TrainingSetHealthBaselinePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    //
    // Three hours a day apart, each kind's samples over the 40 days before the first and the day
    // after the last, at whole ten minutes and of whole values, so the sums come out exact in either
    // order. Each sample counts from its end. Day k of an hour is the samples ending after k + 1 days
    // before it and no later than k days before; a measurement's day is its latest sample's value (the
    // lowest of those ending then), the steps', a food's and the water's its sum, and a logged
    // amount's its sum or 0 from day 1 through the oldest day holding one; at least 7 days give a
    // median.
    @Test(.tags(.randomized))
    func theBaselinesAreTheMedianOfThirtyDaysByAScanOfEverySample() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 60, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let first = Date(timeIntervalSince1970: 1_797_422_400)
            let day: TimeInterval = 86_400
            let hourDates = (0 ..< 3).map { first.addingTimeInterval(Double($0) * day) }
            let entries = hourDates.map { date in
                PressureHistoryEntry.reading(
                    PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: date, source: .weather)
                )
            }
            let kinds: [HealthDataType] = [
                .heartRateVariability, .restingHeartRate, .wristTemperature, .steps, .caffeine, .alcoholicBeverages,
                .sleepingBreathingDisturbances, .bloodPressureSystolic, .bloodPressureDiastolic, .dietaryEnergy, .dietarySugar,
                .dietarySodium, .dietaryCarbohydrates, .dietaryProtein, .dietaryFat, .water
            ]
            var samples: [HealthDataType: [HealthSample]] = [:]
            for type in kinds {
                let density = generator.integer(in: 0 ... 60)
                samples[type] = (0 ..< density).map { _ in
                    let end = first.addingTimeInterval(TimeInterval(generator.integer(in: -40 * 144 ... 3 * 144) * 600))
                    let length = TimeInterval(generator.integer(in: 0 ... 6) * 600)
                    return HealthSample(start: end.addingTimeInterval(-length), end: end, value: Double(generator.integer(in: 0 ... 9)))
                }
            }
            let health = samples
            func median(_ values: [Double]) -> Double? {
                guard values.count >= 7 else { return nil }
                let sorted = values.sorted()
                return sorted.count % 2 == 0 ? (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2 : sorted[sorted.count / 2]
            }
            func reference(at hour: Date) -> TrainingExample.HealthBaselines {
                func days(_ type: HealthDataType) -> [[HealthSample]] {
                    (1 ... 30).map { daysBack in
                        let lower = hour.addingTimeInterval(-Double(daysBack + 1) * day)
                        let upper = hour.addingTimeInterval(-Double(daysBack) * day)
                        return (health[type] ?? []).filter { $0.end > lower && $0.end <= upper }
                    }
                }
                func latest(_ type: HealthDataType) -> Double? {
                    median(days(type).compactMap { samples in
                        guard let last = samples.map(\.end).max() else { return nil }
                        return samples.filter { $0.end == last }.map(\.value).min()
                    })
                }
                func logged(_ type: HealthDataType) -> Double? {
                    let sums = days(type).map { $0.isEmpty ? nil : $0.map(\.value).reduce(0, +) }
                    guard let oldest = sums.lastIndex(where: { $0 != nil }) else { return nil }
                    return median((0 ... oldest).map { sums[$0] ?? 0 })
                }
                func recorded(_ type: HealthDataType) -> Double? {
                    median(days(type).filter { !$0.isEmpty }.map { $0.map(\.value).reduce(0, +) })
                }
                return TrainingExample.HealthBaselines(
                    heartRateVariability: latest(.heartRateVariability),
                    restingHeartRate: latest(.restingHeartRate),
                    wristTemperature: latest(.wristTemperature),
                    steps: recorded(.steps),
                    caffeine: logged(.caffeine),
                    alcoholicBeverages: logged(.alcoholicBeverages),
                    sleepingBreathingDisturbances: latest(.sleepingBreathingDisturbances),
                    bloodPressureSystolic: latest(.bloodPressureSystolic),
                    bloodPressureDiastolic: latest(.bloodPressureDiastolic),
                    dietaryEnergy: recorded(.dietaryEnergy),
                    dietarySugar: recorded(.dietarySugar),
                    dietarySodium: recorded(.dietarySodium),
                    dietaryCarbohydrates: recorded(.dietaryCarbohydrates),
                    dietaryProtein: recorded(.dietaryProtein),
                    dietaryFat: recorded(.dietaryFat),
                    water: recorded(.water)
                )
            }

            let sut = try? TrainingSet(
                entries: entries,
                migraineStarts: [],
                hours: first ..< first.addingTimeInterval(3 * day),
                health: HealthSamples(health)
            )

            #expect(sut?.examples.count == 3, "seed \(seed)")
            for example in sut?.examples ?? [] {
                #expect(example.features.health.baselines == reference(at: example.hour), "seed \(seed)")
            }
        }
    }
}
