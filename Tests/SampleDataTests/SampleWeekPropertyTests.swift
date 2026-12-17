// Property tests: any seed and end give a week that keeps the history's bounds and tells the story
// the screens are checked with, found by brute force over the readings. Each test is
// self-contained; see SampleWeekTests.swift for hand-worked cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureTrend
import PropertyBased
import SampleData
import Sampling
import Testing

@Suite("SampleData: properties", .timeLimit(.minutes(1)))
struct SampleWeekPropertyTests {
    // propertyCheck supplies only the seed; the week's seed and its end are drawn from a SwiftPRNG
    // generator through its platform-stable draws, so a failure replays from the seed in its message:
    // swap `seeds` for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Ends fall on any millisecond of the years around 2026.
    @Test("Any week keeps one weather reading an hour and one barometer reading a minute, none after its end", .tags(.randomized))
    func anyWeekKeepsTheHistorysBounds() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let weekSeed = generator.next()
            let end = Date(timeIntervalSince1970: Double(generator.integer(in: 1_600_000_000_000 ... 2_000_000_000_000)) / 1_000)

            let actual = SampleWeek(endingAt: end, seed: weekSeed)

            let weatherTimes = actual.weather.map(\.timestamp.timeIntervalSince1970)
            let barometerTimes = actual.barometer.map(\.timestamp.timeIntervalSince1970)
            let lastHour = (end.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
            let lastMinute = (end.timeIntervalSince1970 / 60).rounded(.down) * 60
            #expect(weatherTimes.count == 168, "seed \(seed)")
            #expect(barometerTimes.count == 180, "seed \(seed)")
            #expect(actual.migraineStarts.count == 3, "seed \(seed)")
            #expect(weatherTimes.last == lastHour, "seed \(seed)")
            #expect(barometerTimes.last == lastMinute, "seed \(seed)")
            #expect(zip(weatherTimes, weatherTimes.dropFirst()).allSatisfy { $1 - $0 == 3_600 }, "seed \(seed)")
            #expect(zip(barometerTimes, barometerTimes.dropFirst()).allSatisfy { $1 - $0 == 60 }, "seed \(seed)")
            #expect(actual.readings.allSatisfy { $0.timestamp <= end }, "seed \(seed)")
            #expect(actual.migraineStarts.allSatisfy { $0 <= end }, "seed \(seed)")
            #expect(actual.migraineStarts == actual.migraineStarts.sorted(), "seed \(seed)")
        }
    }

    // The reference: every pair of weather readings, the later no more than the window after the
    // earlier, and the most the pressure fell between them; and the changes into the newest hour read
    // straight off the list, an hour a reading, against the trend's bands (falling from 1 hPa down in
    // three hours) and the 6 hPa a day that counts as high risk.
    @Test("Any week ends falling, 6 hPa down within 24 hours, with a migraine as the drop starts", .tags(.randomized))
    func anyWeekEndsPartwayThroughTheDrop() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let weekSeed = generator.next()
            let end = Date(timeIntervalSince1970: Double(generator.integer(in: 1_600_000_000_000 ... 2_000_000_000_000)) / 1_000)
            func largestDrop(in readings: [PressureReading], within window: TimeInterval) -> Double {
                var largest = 0.0
                for earlier in readings {
                    for later in readings where later.timestamp > earlier.timestamp
                        && later.timestamp.timeIntervalSince(earlier.timestamp) <= window {
                        let drop = earlier.pressure.converted(to: .hectopascals).value - later.pressure.converted(to: .hectopascals).value
                        largest = max(largest, drop)
                    }
                }
                return largest
            }
            func change(_ readings: [PressureReading], overHours hours: Int) -> Double {
                let newest = readings[readings.count - 1].pressure.converted(to: .hectopascals).value
                let earlier = readings[readings.count - 1 - hours].pressure.converted(to: .hectopascals).value
                return newest - earlier
            }

            let actual = SampleWeek(endingAt: end, seed: weekSeed)

            #expect(largestDrop(in: actual.weather, within: 12 * 3_600) >= 8, "seed \(seed)")
            #expect(change(actual.weather, overHours: 24) <= -6, "seed \(seed)")
            #expect(change(actual.weather, overHours: 3) <= -1, "seed \(seed)")
            let newest = actual.weather.last?.timestamp ?? .distantPast
            let trend = PressureTendency(readings: actual.weather, at: newest).trend
            #expect(trend == .falling || trend == .fallingFast, "seed \(seed)")
            let lastDay = DateInterval(start: end.addingTimeInterval(-24 * 3_600), end: end)
            #expect(
                actual.migraineStarts.contains { lastDay.contains($0) && abs($0.timeIntervalSince(actual.drop.start)) <= 3 * 3_600 },
                "seed \(seed)"
            )
        }
    }
}
