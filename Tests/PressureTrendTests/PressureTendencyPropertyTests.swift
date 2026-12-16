// Property tests: constant pressure always reads steady, and any history gives what a naive
// reference gives. Each test is self-contained; see PressureTendencyTests.swift for hand-worked
// cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import PressureTrend

@Suite("PressureTrend: properties", .timeLimit(.minutes(1)))
struct PressureTendencyPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Readings come at most half an hour apart from 25 hours before `now` to `now`, so both
    // changes can always be measured.
    @Test("A history of constant pressure with no long gaps reads steady, with no change", .tags(.randomized))
    func aConstantPressureReadsSteady() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_349_200)
            let pressure = Measurement(value: generator.uniform(in: 80 ..< 110), unit: UnitPressure.kilopascals)
            var timestamp = now
            var readings: [PressureReading] = []
            while timestamp >= now.addingTimeInterval(-25 * 3_600) {
                readings.append(PressureReading(pressure: pressure, timestamp: timestamp, source: .weather))
                timestamp = timestamp.addingTimeInterval(-Double(generator.integer(in: 1 ... 1_800)))
            }
            let expectedChange = Measurement(value: 0, unit: UnitPressure.hectopascals)
            let expectedTrend = PressureTendency.Trend.steady

            let sut = PressureTendency(readings: readings.reversed(), at: now)

            #expect(sut.threeHourChange == expectedChange, "seed \(seed)")
            #expect(sut.twentyFourHourChange == expectedChange, "seed \(seed)")
            #expect(sut.trend == expectedTrend, "seed \(seed)")
        }
    }

    // Same seeding as above. Readings anywhere, gaps and all, so a change may be unknown; any change
    // that is known is none, and the trend is never rising or falling.
    @Test("A history of constant pressure never reads rising or falling", .tags(.randomized))
    func aConstantPressureNeverReadsRisingOrFalling() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_349_200)
            let pressure = Measurement(value: generator.uniform(in: 80 ..< 110), unit: UnitPressure.kilopascals)
            let readings = (0 ..< generator.integer(in: 0 ... 30)).map { _ in
                PressureReading(
                    pressure: pressure,
                    timestamp: now.addingTimeInterval(-Double(generator.integer(in: 0 ... 26 * 3_600))),
                    source: .weather
                )
            }
            let expectedChange = Measurement(value: 0, unit: UnitPressure.hectopascals)
            let expectedTrends: Set<PressureTendency.Trend> = [.steady, .unknown]

            let sut = PressureTendency(readings: readings, at: now)

            #expect(sut.threeHourChange.map { $0 == expectedChange } ?? true, "seed \(seed)")
            #expect(sut.twentyFourHourChange.map { $0 == expectedChange } ?? true, "seed \(seed)")
            #expect(expectedTrends.contains(sut.trend), "seed \(seed)")
            #expect((sut.trend == .steady) == (sut.threeHourChange != nil), "seed \(seed)")
        }
    }

    // Same seeding as above. Timestamps fall on five-minute steps and pressures on half
    // hectopascals, so readings share moments, sit exactly half an hour from the times asked for,
    // tie for closest, and change by exactly one and two hectopascals.
    @Test("Any history gives the tendency a naive reference gives", .tags(.randomized))
    func anyHistoryMatchesTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_349_200)
            let readings = (0 ..< generator.integer(in: 0 ... 40)).map { _ in
                PressureReading(
                    pressure: Measurement(value: 1_000 + Double(generator.integer(in: -8 ... 8)) / 2, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(generator.integer(in: -302 ... 2)) * 300),
                    source: .weather
                )
            }
            let expected = ReferenceTendency(readings: readings, now: now)

            let sut = PressureTendency(readings: readings, at: now)

            #expect(sut.threeHourChange?.value == expected.threeHourChange, "seed \(seed)")
            #expect(sut.twentyFourHourChange?.value == expected.twentyFourHourChange, "seed \(seed)")
            #expect(sut.trend == expected.trend, "seed \(seed)")
        }
    }
}

/// The tendency worked out the slow, obvious way: oldest first, scanning every reading for each
/// question.
private struct ReferenceTendency {
    let threeHourChange: Double?
    let twentyFourHourChange: Double?
    let trend: PressureTendency.Trend

    init(readings: [PressureReading], now: Date) {
        let sorted = readings.sorted { $0.timestamp < $1.timestamp }
        guard let newest = sorted.last?.timestamp, now.timeIntervalSince(newest) <= 1_800 else {
            threeHourChange = nil
            twentyFourHourChange = nil
            trend = .unknown
            return
        }
        threeHourChange = Self.change(in: sorted, newest: newest, hours: 3)
        twentyFourHourChange = Self.change(in: sorted, newest: newest, hours: 24)
        if let change = threeHourChange {
            if change <= -2 {
                trend = .fallingFast
            } else if change <= -1 {
                trend = .falling
            } else if change >= 1 {
                trend = .rising
            } else {
                trend = .steady
            }
        } else {
            trend = .unknown
        }
    }

    private static func change(in sorted: [PressureReading], newest: Date, hours: Double) -> Double? {
        let target = newest.addingTimeInterval(-hours * 3_600)
        var best: Date?
        // Oldest first, so on a tie in distance the earlier one is already the best.
        for reading in sorted {
            let distance = abs(reading.timestamp.timeIntervalSince(target))
            guard distance <= 1_800 else { continue }
            if let current = best, abs(current.timeIntervalSince(target)) <= distance { continue }
            best = reading.timestamp
        }
        guard let best else { return nil }
        return pressure(in: sorted, at: newest) - pressure(in: sorted, at: best)
    }

    private static func pressure(in sorted: [PressureReading], at moment: Date) -> Double {
        var values: [Double] = []
        for reading in sorted where reading.timestamp == moment {
            values.append(reading.pressure.converted(to: .hectopascals).value)
        }
        values.sort()
        if values.count % 2 == 1 {
            return values[values.count / 2]
        }
        return (values[values.count / 2 - 1] + values[values.count / 2]) / 2
    }
}
