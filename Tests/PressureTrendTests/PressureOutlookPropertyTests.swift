// Property tests: a flat forecast through the day is always steady, and any forecast gives what a
// naive reference gives. Each test is self-contained; see PressureOutlookTests.swift for
// hand-worked cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import PressureTrend

@Suite("PressureOutlook: properties", .timeLimit(.minutes(1)))
struct PressureOutlookPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("A forecast at the newest reading's pressure through the day is steady", .tags(.randomized))
    func aFlatForecastThroughTheDayIsSteady() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let pressure = Measurement(value: generator.uniform(in: 80 ..< 110), unit: UnitPressure.kilopascals)
            let latest = PressureReading(pressure: pressure, timestamp: now, source: .weather)
            let hours = generator.integer(in: 24 ... 168)
            let forecast = (0 ... hours).map { hour in
                PressureReading(pressure: pressure, timestamp: now.addingTimeInterval(Double(hour) * 3_600), source: .forecast)
            }
            // Rotated and maybe reversed rather than shuffled, as the standard library's shuffle may
            // change between Swift releases.
            let cut = generator.integer(in: 0 ... hours)
            let rotated = Array(forecast[cut...] + forecast[..<cut])
            let ordered = generator.bernoulli(0.5) ? Array(rotated.reversed()) : rotated
            let expected = PressureOutlook.steady

            let actual = PressureOutlook(from: latest, now: now, forecast: ordered)

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // Same seeding as above. Timestamps fall on half-hour steps from before the newest reading to
    // past the day, and pressures on quarter hectopascals, so hours share moments, tie for furthest,
    // sit exactly on the day's ends, and change by exactly 2 hectopascals; some readings are of
    // other sources. Now falls on the same steps, from before the reading to hours after it, so
    // hours sit exactly on it. It draws last.
    @Test("Any forecast gives the outlook a naive reference gives", .tags(.randomized))
    func anyForecastMatchesTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let latest = PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: now, source: .weather)
            let sources: [PressureSource] = [.forecast, .forecast, .forecast, .weather, .barometer]
            let forecast = (0 ..< generator.integer(in: 0 ... 60)).map { _ in
                PressureReading(
                    pressure: Measurement(value: 1_000 + Double(generator.integer(in: -16 ... 16)) / 4, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(generator.integer(in: -2 ... 52)) * 1_800),
                    source: sources[generator.integer(in: 0 ... sources.count - 1)]
                )
            }
            let current = now.addingTimeInterval(Double(generator.integer(in: -2 ... 12)) * 1_800)
            let expected = ReferenceOutlook.outlook(from: latest, now: current, forecast: forecast)

            let actual = PressureOutlook(from: latest, now: current, forecast: forecast)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}

/// The outlook worked out the slow, obvious way: every hour of the day scanned in order, each with
/// every reading taken then.
private enum ReferenceOutlook {
    static func outlook(from latest: PressureReading, now: Date, forecast: [PressureReading]) -> PressureOutlook? {
        let base = latest.pressure.converted(to: .hectopascals).value
        let start = latest.timestamp > now ? latest.timestamp : now
        let end = start.addingTimeInterval(24 * 3_600)
        var times: [Date] = []
        for reading in forecast
        where reading.source == .forecast && reading.timestamp > latest.timestamp && reading.timestamp > now && reading.timestamp <= end {
            if !times.contains(reading.timestamp) {
                times.append(reading.timestamp)
            }
        }
        times.sort()
        var best: (time: Date, change: Double)?
        for time in times {
            let change = pressure(in: forecast, at: time) - base
            if let current = best, abs(current.change) >= abs(change) { continue }
            best = (time, change)
        }
        guard let best else { return nil }
        if best.change >= 2 {
            return .rising(PressureOutlook.Change(size: Measurement(value: best.change, unit: .hectopascals), time: best.time))
        }
        if best.change <= -2 {
            return .falling(PressureOutlook.Change(size: Measurement(value: -best.change, unit: .hectopascals), time: best.time))
        }
        guard let last = times.last, end.timeIntervalSince(last) <= 3_600 else { return nil }
        return .steady
    }

    private static func pressure(in readings: [PressureReading], at moment: Date) -> Double {
        var values: [Double] = []
        for reading in readings where reading.source == .forecast && reading.timestamp == moment {
            values.append(reading.pressure.converted(to: .hectopascals).value)
        }
        values.sort()
        if values.count % 2 == 1 {
            return values[values.count / 2]
        }
        return (values[values.count / 2 - 1] + values[values.count / 2]) / 2
    }
}
