// Property tests: any set of entries gives the timeline a naive reference gives. Each test is
// self-contained; see PressureTimelineTests.swift for hand-worked cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PressureUnits
import PropertyBased
import Sampling
import Testing
@testable import PressureTimelineModule

@Suite("PressureTimelineModule: properties", .timeLimit(.minutes(1)))
struct PressureTimelinePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Entries fall on whole seconds over three hours, ten days or three years, so they share
    // buckets, sit on their edges, and take every width from a minute to several days; a few are
    // hours summed up, with counts past both ends of what they may stand for, and a few are damaged.
    @Test("Any entries give the timeline a naive reference gives", .tags(.randomized))
    func anyEntriesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let spans = [3 * 3_600, 10 * 86_400, 3 * 365 * 86_400]
            let span = spans[generator.integer(in: 0 ... 2)]
            let entries = (0 ..< generator.integer(in: 0 ... 40)).map { _ in
                let offset = generator.integer(in: 0 ... span)
                let source: PressureSource = generator.bernoulli(0.5) ? .weather : .barometer
                let pressure = if generator.bernoulli(0.05) {
                    Measurement(value: [Double.nan, 0, -1, 2_000, .infinity][generator.integer(in: 0 ... 4)], unit: UnitPressure.hectopascals)
                } else if generator.bernoulli(0.5) {
                    Measurement(value: Double(generator.integer(in: 100_000 ... 100_800)) / 100, unit: UnitPressure.hectopascals)
                } else {
                    Measurement(value: Double(generator.integer(in: 29_500 ... 30_300)) / 1_000, unit: UnitPressure.inchesOfMercury)
                }
                guard generator.bernoulli(0.2) else {
                    return PressureHistoryEntry.reading(PressureReading(pressure: pressure, timestamp: midnight + Double(offset), source: source))
                }
                return PressureHistoryEntry.hourly(HourlyPressure(
                    start: midnight + Double(offset / 3_600 * 3_600),
                    mean: pressure,
                    minimum: pressure,
                    maximum: pressure,
                    count: generator.integer(in: -2 ... 70),
                    source: source,
                    location: nil
                ))
            }
            let source: PressureSource = generator.bernoulli(0.5) ? .weather : .barometer
            let unit: PressureUnit = generator.bernoulli(0.5) ? .hectopascals : .inchesOfMercury
            let expected = ReferenceTimeline(entries: entries, source: source, unit: unit)

            let sut = PressureTimeline(entries: entries, source: source, unit: unit)

            let actualPoints = sut.segments.flatMap(\.points)
            #expect(sut.bucketWidth == expected.width, "seed \(seed)")
            #expect(sut.segments.map { $0.points.map(\.time) } == expected.segmentTimes, "seed \(seed)")
            #expect(actualPoints.count == expected.means.count, "seed \(seed)")
            #expect(actualPoints.count <= PressureTimeline.maximumPointCount, "seed \(seed)")
            #expect(actualPoints.allSatisfy { $0.pressure.unit == unit.dimension }, "seed \(seed)")
            for (actual, mean) in zip(actualPoints, expected.means) {
                #expect(abs(actual.pressure.value - mean) <= 1e-9 * abs(mean), "seed \(seed)")
            }
            #expect(sut.pressureRange?.lowerBound.value == actualPoints.map(\.pressure.value).min(), "seed \(seed)")
            #expect(sut.pressureRange?.upperBound.value == actualPoints.map(\.pressure.value).max(), "seed \(seed)")
        }
    }
}

/// The timeline worked out the slow, obvious way: entries sorted, whole seconds divided as integers,
/// each width tried in turn, and the buckets walked in order.
private struct ReferenceTimeline {
    var width: TimeInterval
    var segmentTimes: [[Date]] = []
    var means: [Double] = []

    init(entries: [PressureHistoryEntry], source: PressureSource, unit: PressureUnit) {
        let shortest = source == .weather ? 3_600 : 60
        let samples: [Sample] = entries.compactMap { entry in
            let pressure: Measurement<UnitPressure>
            let weight: Int
            let entrySource: PressureSource
            switch entry {
            case .reading(let reading):
                (pressure, weight, entrySource) = (reading.pressure, 1, reading.source)
            case .hourly(let hourly):
                (pressure, weight, entrySource) = (hourly.mean, Swift.min(Swift.max(hourly.count, 0), 60), hourly.source)
            }
            let hectopascals = pressure.converted(to: .hectopascals).value
            guard entrySource == source, weight > 0, hectopascals > 0, hectopascals < 2_000 else { return nil }
            return Sample(
                second: Int(entry.timestamp.timeIntervalSinceReferenceDate),
                value: pressure.converted(to: unit.dimension).value,
                weight: weight
            )
        }
        .sorted { $0.second < $1.second }
        guard let first = samples.first?.second, let last = samples.last?.second else {
            width = TimeInterval(shortest)
            return
        }
        func count(_ width: Int) -> Int {
            Self.floorDivision(last, width) - Self.floorDivision(first, width) + 1
        }
        let minutes = [1, 2, 5, 10, 15, 30, 60, 120, 180, 360, 720, 1_440]
        var chosen = minutes.map { $0 * 60 }.first { $0 >= shortest && count($0) <= 500 }
        var days = 1
        while chosen == nil {
            days += 1
            if count(days * 86_400) <= 500 {
                chosen = days * 86_400
            }
        }
        let bucketWidth = chosen ?? 0
        width = TimeInterval(bucketWidth)
        var previousBucket: Int?
        var sum = 0.0
        var weight = 0
        for (index, sample) in samples.enumerated() {
            let bucket = Self.floorDivision(sample.second, bucketWidth)
            sum += sample.value * Double(sample.weight)
            weight += sample.weight
            let isLastOfBucket = index == samples.count - 1 || Self.floorDivision(samples[index + 1].second, bucketWidth) != bucket
            guard isLastOfBucket else { continue }
            let time = Date(timeIntervalSinceReferenceDate: TimeInterval(bucket * bucketWidth))
            if let previousBucket, previousBucket == bucket - 1 {
                segmentTimes[segmentTimes.count - 1].append(time)
            } else {
                segmentTimes.append([time])
            }
            means.append(sum / Double(weight))
            previousBucket = bucket
            sum = 0
            weight = 0
        }
    }

    /// An entry's whole second, its pressure in the unit, and how many readings it stands for.
    private struct Sample {
        let second: Int
        let value: Double
        let weight: Int
    }

    private static func floorDivision(_ value: Int, _ divisor: Int) -> Int {
        let quotient = value / divisor
        return value % divisor < 0 ? quotient - 1 : quotient
    }
}
