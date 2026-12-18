// Property tests: any set of entries gives the condition's timeline a naive reference gives. Each
// test is self-contained; see ConditionTimelineTests.swift for hand-worked cases.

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

@Suite("PressureTimelineModule: condition properties", .timeLimit(.minutes(1)))
struct ConditionTimelinePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Entries fall on whole seconds over a day, ten days or three years, so they share buckets, sit
    // on their edges, and take widths from an hour to several days; some are the barometer's, some
    // hours summed up, some carry no conditions or air quality or not this one, and a few carry a
    // damaged value.
    @Test("Any entries give the condition's timeline a naive reference gives", .tags(.randomized))
    func anyEntriesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let spans = [86_400, 10 * 86_400, 3 * 365 * 86_400]
            let span = spans[generator.integer(in: 0 ... 2)]
            let entries = (0 ..< generator.integer(in: 0 ... 40)).map { _ in
                let time = midnight + Double(generator.integer(in: 0 ... span))
                let pressure = Measurement(value: 1_013, unit: UnitPressure.hectopascals)
                let source: PressureSource = generator.bernoulli(0.8) ? .weather : .barometer
                let temperature: Measurement<UnitTemperature>? = if generator.bernoulli(0.2) {
                    nil
                } else if generator.bernoulli(0.05) {
                    Measurement(value: [Double.nan, 100.5, -101, .infinity][generator.integer(in: 0 ... 3)], unit: .celsius)
                } else if generator.bernoulli(0.5) {
                    Measurement(value: Double(generator.integer(in: -400 ... 450)) / 10, unit: .celsius)
                } else {
                    Measurement(value: Double(generator.integer(in: -400 ... 1_130)) / 10, unit: .fahrenheit)
                }
                let humidity: Double? = if generator.bernoulli(0.2) {
                    nil
                } else if generator.bernoulli(0.05) {
                    [Double.nan, -1, 100.5][generator.integer(in: 0 ... 2)]
                } else {
                    Double(generator.integer(in: 0 ... 1_000)) / 10
                }
                let conditions = generator.bernoulli(0.1) ? nil : WeatherConditions(temperature: temperature, relativeHumidity: humidity)
                let index = airQualityIndex(using: &generator)
                let airQuality = generator.bernoulli(0.1) ? nil : AirQuality(pm25: 5, usAirQualityIndex: index)
                guard generator.bernoulli(0.1) else {
                    return PressureHistoryEntry.reading(PressureReading(
                        pressure: pressure, timestamp: time, source: source, conditions: conditions, airQuality: airQuality
                    ))
                }
                return PressureHistoryEntry.hourly(HourlyPressure(
                    start: time, mean: pressure, minimum: pressure, maximum: pressure, count: 60, source: source, location: nil
                ))
            }
            let conditions: [ConditionTimeline.Condition] = [.temperature(.celsius), .temperature(.fahrenheit), .relativeHumidity, .usAirQualityIndex]
            let condition = conditions[generator.integer(in: 0 ... 3)]
            let expected = ReferenceConditionTimeline(entries: entries, condition: condition)

            let sut = ConditionTimeline(entries: entries, condition: condition)

            let actualPoints = sut.segments.flatMap(\.points)
            #expect(sut.bucketWidth == expected.width, "seed \(seed)")
            #expect(sut.segments.map { $0.points.map(\.time) } == expected.segmentTimes, "seed \(seed)")
            #expect(actualPoints.count == expected.means.count, "seed \(seed)")
            #expect(actualPoints.count <= PressureTimeline.maximumPointCount, "seed \(seed)")
            for (actual, mean) in zip(actualPoints, expected.means) {
                #expect(abs(actual.value - mean) <= 1e-9 * max(1, abs(mean)), "seed \(seed)")
            }
            #expect(sut.valueRange?.lowerBound == actualPoints.map(\.value).min(), "seed \(seed)")
            #expect(sut.valueRange?.upperBound == actualPoints.map(\.value).max(), "seed \(seed)")
        }
    }
}

/// An air quality index, missing one time in five and now and then damaged.
private func airQualityIndex(using generator: inout Xoshiro256StarStar) -> Double? {
    if generator.bernoulli(0.2) {
        return nil
    }
    if generator.bernoulli(0.05) {
        return [Double.nan, -1, 1_000.5, .infinity][generator.integer(in: 0 ... 3)]
    }
    return Double(generator.integer(in: 0 ... 5_000)) / 10
}

/// The condition's timeline worked out the slow, obvious way: values filtered and sorted, whole
/// seconds divided as integers, each width tried in turn, and the buckets walked in order.
private struct ReferenceConditionTimeline {
    var width: TimeInterval
    var segmentTimes: [[Date]] = []
    var means: [Double] = []

    init(entries: [PressureHistoryEntry], condition: ConditionTimeline.Condition) {
        let samples: [(second: Int, value: Double)] = entries.compactMap { entry in
            guard case .reading(let reading) = entry, reading.source == .weather else {
                return nil
            }
            return Self.value(of: condition, in: reading).map { (Int(entry.timestamp.timeIntervalSinceReferenceDate), $0) }
        }
        .sorted { $0.second < $1.second }
        guard let first = samples.first?.second, let last = samples.last?.second else {
            width = 3_600
            return
        }
        func count(_ width: Int) -> Int {
            Self.floorDivision(last, width) - Self.floorDivision(first, width) + 1
        }
        let minutes = [60, 120, 180, 360, 720, 1_440]
        var chosen = minutes.map { $0 * 60 }.first { count($0) <= 500 }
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
        var values: [Double] = []
        for (index, sample) in samples.enumerated() {
            let bucket = Self.floorDivision(sample.second, bucketWidth)
            values.append(sample.value)
            let isLastOfBucket = index == samples.count - 1 || Self.floorDivision(samples[index + 1].second, bucketWidth) != bucket
            guard isLastOfBucket else { continue }
            let time = Date(timeIntervalSinceReferenceDate: TimeInterval(bucket * bucketWidth))
            if let previousBucket, previousBucket == bucket - 1 {
                segmentTimes[segmentTimes.count - 1].append(time)
            } else {
                segmentTimes.append([time])
            }
            means.append(values.reduce(0, +) / Double(values.count))
            previousBucket = bucket
            values = []
        }
    }

    /// The condition's value in `reading` in its unit, or nil when it is missing or out of its
    /// counted range (-100 to 100 °C, 0 to 100 percent, an index of 0 to 1,000).
    private static func value(of condition: ConditionTimeline.Condition, in reading: PressureReading) -> Double? {
        switch condition {
        case .temperature(let unit):
            guard let temperature = reading.conditions?.temperature else { return nil }
            let celsius = temperature.converted(to: .celsius).value
            return celsius >= -100 && celsius <= 100 ? temperature.converted(to: unit.dimension).value : nil
        case .relativeHumidity:
            guard let humidity = reading.conditions?.relativeHumidity else { return nil }
            return humidity >= 0 && humidity <= 100 ? humidity : nil
        case .usAirQualityIndex:
            guard let index = reading.airQuality?.usAirQualityIndex else { return nil }
            return index >= 0 && index <= 1_000 ? index : nil
        }
    }

    private static func floorDivision(_ value: Int, _ divisor: Int) -> Int {
        let quotient = value / divisor
        return value % divisor < 0 ? quotient - 1 : quotient
    }
}
