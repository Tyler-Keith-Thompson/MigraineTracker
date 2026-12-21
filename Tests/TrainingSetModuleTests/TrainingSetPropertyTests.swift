// Property tests: any history and log give the examples a naive reference gives, whatever order
// they come in. Each test is self-contained; see TrainingSetTests.swift for hand-worked cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
@testable import TrainingSetModule

@Suite("TrainingSetModule: properties", .timeLimit(.minutes(1)))
struct TrainingSetPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Over three days, weather readings fall mostly on the hour and otherwise up to 40 minutes
    // either side of it, barometer readings on any second, and a few entries are hours summed up
    // (some standing for no reading) or damaged; so readings share moments and leave hours and windows
    // empty. The exact edges of the tolerances and the horizon are rare here; TrainingSetTests
    // pins each. Migraine starts and the range's ends fall on any
    // second around the readings.
    @Test("Any history gives the examples a naive reference gives, in any order", .tags(.randomized))
    func anyHistoryMatchesTheReferenceInAnyOrder() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = 1_797_379_200
            let spanInHours = 72
            let entries = (0 ..< generator.integer(in: 0 ... 80)).map { _ in
                let source: PressureSource = generator.bernoulli(0.5) ? .weather : .barometer
                let pressure = if generator.bernoulli(0.05) {
                    Measurement(value: [Double.nan, 0, -1, 2_000, .infinity][generator.integer(in: 0 ... 4)], unit: UnitPressure.hectopascals)
                } else if generator.bernoulli(0.5) {
                    Measurement(value: Double(generator.integer(in: 99_000 ... 103_000)) / 100, unit: UnitPressure.hectopascals)
                } else {
                    Measurement(value: Double(generator.integer(in: 29_200 ... 30_500)) / 1_000, unit: UnitPressure.inchesOfMercury)
                }
                let hour = generator.integer(in: -26 ... spanInHours)
                if generator.bernoulli(0.15) {
                    return PressureHistoryEntry.hourly(HourlyPressure(
                        start: Date(timeIntervalSince1970: Double(midnight + hour * 3_600)),
                        mean: pressure,
                        minimum: pressure,
                        maximum: pressure,
                        count: generator.integer(in: -1 ... 60),
                        source: source,
                        location: nil
                    ))
                }
                let offset = switch (source, generator.bernoulli(0.6)) {
                case (.weather, true): 0
                case (.weather, false): generator.integer(in: -2_400 ... 2_400)
                case (.barometer, _): generator.integer(in: -3_599 ... 0)
                // Never drawn: the history keeps no forecast.
                case (.forecast, _): 0
                }
                return PressureHistoryEntry.reading(PressureReading(
                    pressure: pressure,
                    timestamp: Date(timeIntervalSince1970: Double(midnight + hour * 3_600 + offset)),
                    source: source
                ))
            }
            let migraineStarts = (0 ..< generator.integer(in: 0 ... 6)).map { _ in
                generator.bernoulli(0.05)
                    ? Date(timeIntervalSince1970: .nan)
                    : Date(timeIntervalSince1970: Double(midnight + generator.integer(in: -3_600 ... (spanInHours + 30) * 3_600)))
            }
            let lowerBound = midnight + generator.integer(in: -3_600 ... spanInHours * 3_600)
            let upperBound = lowerBound + generator.integer(in: 0 ... spanInHours * 3_600)
            let horizonInHours = generator.integer(in: 1 ... 30)
            let shuffledEntries = generator.shuffled(entries)
            let shuffledStarts = generator.shuffled(migraineStarts)
            let hours = Date(timeIntervalSince1970: Double(lowerBound)) ..< Date(timeIntervalSince1970: Double(upperBound))
            let expected = ReferenceExamples(
                entries: entries,
                migraineStarts: migraineStarts,
                lowerBound: lowerBound,
                upperBound: upperBound,
                horizonInHours: horizonInHours
            ).examples

            let sut = try TrainingSet(entries: entries, migraineStarts: migraineStarts, hours: hours, horizonInHours: horizonInHours)
            let shuffled = try TrainingSet(entries: shuffledEntries, migraineStarts: shuffledStarts, hours: hours, horizonInHours: horizonInHours)

            #expect(sut.examples == expected, "seed \(seed)")
            #expect(shuffled.examples == sut.examples, "seed \(seed)")
        }
    }
}

/// The examples worked out the slow, obvious way: for every whole hour of the range, in whole
/// seconds, each series' pressure found by looking through every reading.
private struct ReferenceExamples {
    var examples: [TrainingExample] = []

    init(entries: [PressureHistoryEntry], migraineStarts: [Date], lowerBound: Int, upperBound: Int, horizonInHours: Int) {
        let samples: [Sample] = entries.compactMap { entry in
            let sample = switch entry {
            case .reading(let reading):
                Sample(source: reading.source, second: Int(reading.timestamp.timeIntervalSince1970), pressure: reading.pressure)
            case .hourly(let hourly):
                Sample(source: hourly.source, second: Int(hourly.start.timeIntervalSince1970) + 3_600, pressure: hourly.mean)
            }
            if case .hourly(let hourly) = entry, hourly.count < 1 {
                return nil
            }
            guard sample.hectopascals.isFinite, sample.hectopascals > 0, sample.hectopascals < 2_000 else { return nil }
            return sample
        }
        let starts = migraineStarts.map(\.timeIntervalSince1970).filter(\.isFinite).map { Int($0) }
        func level(_ source: PressureSource, at hour: Int) -> Double? {
            let time = hour * 3_600
            let tolerance = source == .weather ? 1_800 : 300
            var best: Sample?
            for sample in samples where sample.source == source && sample.second <= time && time - sample.second <= tolerance {
                if let kept = best, kept.second > sample.second || (kept.second == sample.second && kept.hectopascals <= sample.hectopascals) {
                    continue
                }
                best = sample
            }
            return best?.hectopascals
        }
        func features(_ source: PressureSource, at hour: Int) -> TrainingExample.SeriesFeatures? {
            guard let now = level(source, at: hour) else { return nil }
            return TrainingExample.SeriesFeatures(
                level: now,
                rateOfChange: level(source, at: hour - 1).map { now - $0 },
                threeHourChange: level(source, at: hour - 3).map { now - $0 },
                sixHourChange: level(source, at: hour - 6).map { now - $0 },
                twelveHourChange: level(source, at: hour - 12).map { now - $0 },
                twentyFourHourChange: level(source, at: hour - 24).map { now - $0 }
            )
        }
        // What follows the hour, from the weather's levels after it: the changes to 6, 12 and 24
        // hours on, and the lowest of the 24 hours after, the first such, once every one is known.
        func ahead(at hour: Int, now: Double) -> TrainingExample.ForecastFeatures {
            let laters = (1 ... 24).map { level(.weather, at: hour + $0) }
            var low: TrainingExample.LowAhead?
            if laters.allSatisfy({ $0 != nil }) {
                let values = laters.compactMap(\.self)
                let lowest = values.min() ?? now
                low = TrainingExample.LowAhead(change: lowest - now, hoursToLow: (values.firstIndex(of: lowest) ?? 0) + 1)
            }
            return TrainingExample.ForecastFeatures(
                pressure: .init(
                    sixHourChange: laters[5].map { $0 - now },
                    twelveHourChange: laters[11].map { $0 - now },
                    twentyFourHourChange: laters[23].map { $0 - now }
                ),
                pressureLow: low
            )
        }
        var hour = Self.ceilingDivision(lowerBound, 3_600)
        while hour * 3_600 < upperBound {
            defer { hour += 1 }
            guard let weather = features(.weather, at: hour) else { continue }
            let time = hour * 3_600
            examples.append(TrainingExample(
                hour: Date(timeIntervalSince1970: Double(time)),
                features: TrainingExample.Features(
                    weather: weather,
                    barometer: features(.barometer, at: hour),
                    forecast: ahead(at: hour, now: weather.level),
                    time: Self.gmtTime(at: time)
                ),
                label: starts.contains { $0 > time && $0 <= time + horizonInHours * 3_600 }
            ))
        }
    }

    // From the seconds alone: 1970-01-01, day 0, was a Thursday, the fifth day of a week from Sunday.
    /// The time features of `time`, in seconds since 1970, in GMT.
    private static func gmtTime(at time: Int) -> TrainingExample.TimeFeatures {
        let day = Int((Double(time) / 86_400).rounded(.down))
        let hourOfDay = Double(time - day * 86_400) / 3_600
        let weekday = ((day + 4) % 7 + 7) % 7
        return TrainingExample.TimeFeatures(
            hourSine: sin(2 * Double.pi * hourOfDay / 24),
            hourCosine: cos(2 * Double.pi * hourOfDay / 24),
            weekdaySine: sin(2 * Double.pi * Double(weekday) / 7),
            weekdayCosine: cos(2 * Double.pi * Double(weekday) / 7),
            isWeekend: weekday == 0 || weekday == 6,
            isHoliday: nil
        )
    }

    /// A reading's source, whole second and pressure in hectopascals.
    private struct Sample {
        let source: PressureSource
        let second: Int
        let hectopascals: Double

        init(source: PressureSource, second: Int, pressure: Measurement<UnitPressure>) {
            self.source = source
            self.second = second
            hectopascals = pressure.converted(to: .hectopascals).value
        }
    }

    private static func ceilingDivision(_ value: Int, _ divisor: Int) -> Int {
        let quotient = value / divisor
        return value % divisor > 0 ? quotient + 1 : quotient
    }
}
