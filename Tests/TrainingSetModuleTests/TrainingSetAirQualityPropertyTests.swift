// Property tests: any history of air quality gives the air quality features a naive reference
// gives, whatever order the entries come in. Each test is self-contained; see
// TrainingSetAirQualityTests.swift for hand-worked cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
@testable import TrainingSetModule

@Suite("TrainingSetModule: air quality properties", .timeLimit(.minutes(1)))
struct TrainingSetAirQualityPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Over three days, weather readings fall mostly on the hour and otherwise up to 40 minutes either
    // side of it, often sharing a moment; most carry air quality, each value present four times in
    // five, in quarters or, now and then, damaged. A few barometer readings carry air quality too,
    // which never counts. So hours go missing inside every change's window.
    @Test("Any air quality gives the features a naive reference gives, in any order", .tags(.randomized))
    func anyAirQualityMatchesTheReferenceInAnyOrder() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = 1_797_379_200
            let spanInHours = 72
            func quarters(in range: ClosedRange<Int>) -> Double? {
                guard generator.bernoulli(0.8) else { return nil }
                if generator.bernoulli(0.03) {
                    return [Double.nan, .infinity, -.infinity, 1e7, -1e6][generator.integer(in: 0 ... 4)]
                }
                return Double(generator.integer(in: range)) / 4
            }
            func airQuality() -> AirQuality {
                AirQuality(
                    pm25: quarters(in: -4 ... 20_004),
                    pm10: quarters(in: -4 ... 20_004),
                    ozone: quarters(in: -4 ... 20_004),
                    nitrogenDioxide: quarters(in: -4 ... 20_004),
                    usAirQualityIndex: quarters(in: -4 ... 4_004),
                    alderPollen: quarters(in: -4 ... 400_004),
                    birchPollen: quarters(in: -4 ... 400_004),
                    grassPollen: quarters(in: -4 ... 400_004),
                    mugwortPollen: quarters(in: -4 ... 400_004),
                    olivePollen: quarters(in: -4 ... 400_004),
                    ragweedPollen: quarters(in: -4 ... 400_004)
                )
            }
            let entries = (0 ..< generator.integer(in: 0 ... 120)).map { _ in
                let source: PressureSource = generator.bernoulli(0.9) ? .weather : .barometer
                let hour = generator.integer(in: -26 ... spanInHours)
                let offset = generator.bernoulli(0.7) ? 0 : generator.integer(in: -2_400 ... 2_400)
                return PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 99_000 ... 103_000)) / 100, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: Double(midnight + hour * 3_600 + offset)),
                    source: source,
                    airQuality: generator.bernoulli(0.85) ? airQuality() : nil
                ))
            }
            let lowerBound = midnight + generator.integer(in: -3_600 ... spanInHours * 3_600)
            let upperBound = lowerBound + generator.integer(in: 0 ... spanInHours * 3_600)
            let shuffledEntries = generator.shuffled(entries)
            let hours = Date(timeIntervalSince1970: Double(lowerBound)) ..< Date(timeIntervalSince1970: Double(upperBound))
            let expected = ReferenceAirQuality(entries: entries, lowerBound: lowerBound, upperBound: upperBound).features

            let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)
            let shuffled = try TrainingSet(entries: shuffledEntries, migraineStarts: [], hours: hours)

            let actual = sut.examples.map { ReferenceAirQuality.HourFeatures(hour: $0.hour, airQuality: $0.features.airQuality) }
            #expect(actual == expected, "seed \(seed)")
            #expect(shuffled.examples == sut.examples, "seed \(seed)")
        }
    }
}

/// The air quality features worked out the slow, obvious way: for every whole hour of the range, in
/// whole seconds, that has a weather pressure, each value found by looking through every reading.
private struct ReferenceAirQuality {
    struct HourFeatures: Equatable {
        let hour: Date
        let airQuality: TrainingExample.AirQualityFeatures
    }

    var features: [HourFeatures] = []

    init(entries: [PressureHistoryEntry], lowerBound: Int, upperBound: Int) {
        let readings: [PressureReading] = entries.compactMap { entry in
            guard case .reading(let reading) = entry, reading.source == .weather else { return nil }
            return reading
        }
        func value(_ read: (AirQuality) -> Double?, plausible: ClosedRange<Double>, at hour: Int) -> Double? {
            let time = hour * 3_600
            var best: (second: Int, value: Double)?
            for reading in readings {
                let second = Int(reading.timestamp.timeIntervalSince1970)
                guard second <= time, time - second <= 1_800, let airQuality = reading.airQuality,
                      let value = read(airQuality), value >= plausible.lowerBound, value <= plausible.upperBound
                else { continue }
                if let kept = best, kept.second > second || (kept.second == second && kept.value <= value) {
                    continue
                }
                best = (second, value)
            }
            return best?.value
        }
        func valueFeatures(
            _ read: @escaping (AirQuality) -> Double?,
            plausible: ClosedRange<Double>,
            at hour: Int
        ) -> TrainingExample.AirQualityValueFeatures? {
            guard let now = value(read, plausible: plausible, at: hour) else { return nil }
            return TrainingExample.AirQualityValueFeatures(
                level: now,
                twentyFourHourChange: value(read, plausible: plausible, at: hour - 24).map { now - $0 }
            )
        }
        let pollutants: ClosedRange<Double> = 0 ... 5_000
        let index: ClosedRange<Double> = 0 ... 1_000
        let pollen: ClosedRange<Double> = 0 ... 100_000
        var hour = Self.ceilingDivision(lowerBound, 3_600)
        while hour * 3_600 < upperBound {
            defer { hour += 1 }
            let time = hour * 3_600
            let hasPressure = readings.contains { reading in
                let second = Int(reading.timestamp.timeIntervalSince1970)
                return second <= time && time - second <= 1_800
            }
            guard hasPressure else { continue }
            features.append(HourFeatures(
                hour: Date(timeIntervalSince1970: Double(time)),
                airQuality: TrainingExample.AirQualityFeatures(
                    pm25: valueFeatures({ $0.pm25 }, plausible: pollutants, at: hour),
                    pm10: valueFeatures({ $0.pm10 }, plausible: pollutants, at: hour),
                    ozone: valueFeatures({ $0.ozone }, plausible: pollutants, at: hour),
                    nitrogenDioxide: valueFeatures({ $0.nitrogenDioxide }, plausible: pollutants, at: hour),
                    usAirQualityIndex: valueFeatures({ $0.usAirQualityIndex }, plausible: index, at: hour),
                    alderPollen: valueFeatures({ $0.alderPollen }, plausible: pollen, at: hour),
                    birchPollen: valueFeatures({ $0.birchPollen }, plausible: pollen, at: hour),
                    grassPollen: valueFeatures({ $0.grassPollen }, plausible: pollen, at: hour),
                    mugwortPollen: valueFeatures({ $0.mugwortPollen }, plausible: pollen, at: hour),
                    olivePollen: valueFeatures({ $0.olivePollen }, plausible: pollen, at: hour),
                    ragweedPollen: valueFeatures({ $0.ragweedPollen }, plausible: pollen, at: hour)
                )
            ))
        }
    }

    private static func ceilingDivision(_ value: Int, _ divisor: Int) -> Int {
        let quotient = value / divisor
        return value % divisor > 0 ? quotient + 1 : quotient
    }
}
