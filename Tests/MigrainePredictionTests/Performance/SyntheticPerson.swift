import BarometerService
import Foundation
import Generators
import PressureHistory
import Sampling
import TrainingSetModule

// The sun's daily warmth is a triangle rather than a cosine, whose last bit is each platform's own, so
// a seed gives the same weather everywhere. The features worked out from it can still differ in their
// last bits, as those of the time of day take the platform's sine.
/// A made-up person's weather and ``UnrelatedFeatures``, before anything of their pain: hourly weather
/// that wanders, and what is known of each hour beside it.
///
/// A seed gives the same weather on every platform.
struct SyntheticPerson: Sendable {
    /// The first hour with weather.
    static let start = Date(timeIntervalSince1970: 1_797_379_200)

    /// The seed the person is drawn from.
    let seed: UInt64
    /// How far each hour's pressure is from the usual, in hPa.
    let fronts: [Double]
    /// Each hour with weather for the day before it and the day after, with no log read, earliest first.
    let hours: [TrainingExample]

    /// The weather of `days` days, drawn from `seed`.
    init(seed: UInt64, days: Int) throws {
        self.seed = seed
        var sky = Xoshiro256StarStar(seed: seed)
        let count = days * 24
        func wandering(persistence: Double, step: Double) -> [Double] {
            var value = 0.0
            return (0 ..< count).map { _ in
                value = persistence * value + sky.uniform(in: -step ..< step)
                return value
            }
        }
        let fronts = wandering(persistence: 0.98, step: 3)
        let warmth = wandering(persistence: 0.95, step: 1.5)
        let damp = wandering(persistence: 0.95, step: 4)
        // From 1 at 03:00, the coldest hour, to -1 at 15:00 and back.
        func night(_ hour: Int) -> Double { Double(abs((hour + 21) % 24 - 12)) / 6 - 1 }
        let weather = (0 ..< count).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013 + fronts[hour], unit: .hectopascals),
                timestamp: Self.start.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(
                    temperature: Measurement(value: 15 + warmth[hour] - 5 * night(hour), unit: .celsius),
                    relativeHumidity: min(max(60 + damp[hour], 5), 100)
                )
            ))
        }
        let unrelated = UnrelatedFeatures(seed: seed, hours: count)
        self.fronts = fronts
        hours = try TrainingSet(
            entries: weather,
            migraineStarts: [],
            hours: Self.start.addingTimeInterval(24 * 3_600) ..< Self.start.addingTimeInterval(Double(count - 24) * 3_600)
        ).examples.map { example in
            let hour = Int(example.hour.timeIntervalSince(Self.start) / 3_600)
            return TrainingExample(hour: example.hour, features: unrelated.features(beside: example.features, at: hour), label: false)
        }
    }
}
