// Property test: any weather and forecast give the forecast's line a naive reference gives. Each
// test is self-contained; see ForecastTimelineTests.swift for hand-worked cases.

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

@Suite("PressureTimelineModule: forecast properties", .timeLimit(.minutes(1)))
struct ForecastTimelinePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Hours over two days, the weather's in the first, the forecast's anywhere, some of other
    // sources, and the end on an hour or between two, so hours sit on both edges. Now falls on
    // quarter hours from before midnight to the second day, so it sits on hours, between them, and
    // before and after the weather's last; it draws last.
    @Test("Any weather and forecast give the forecast's line a naive reference gives", .tags(.randomized))
    func anyForecastMatchesTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let weatherEntries = (0 ..< generator.integer(in: 0 ... 10)).map { _ in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 1_000 ... 1_020)), unit: .hectopascals),
                    timestamp: midnight + Double(generator.integer(in: 0 ... 24)) * 3_600,
                    source: .weather
                ))
            }
            let sources: [PressureSource] = [.forecast, .forecast, .weather, .barometer]
            let forecast = (0 ..< generator.integer(in: 0 ... 30)).map { _ in
                PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 1_000 ... 1_020)), unit: .hectopascals),
                    timestamp: midnight + Double(generator.integer(in: 0 ... 48)) * 3_600,
                    source: sources[generator.integer(in: 0 ... sources.count - 1)]
                )
            }
            let end = midnight + Double(generator.integer(in: 0 ... 96)) * 1_800
            let now = midnight + Double(generator.integer(in: -4 ... 120)) * 900
            let weather = PressureTimeline(entries: weatherEntries, source: .weather, unit: .hectopascals)
            let expected = ReferenceForecast.times(weather: weatherEntries, forecast: forecast, now: now, end: end)

            let sut = PressureTimeline(forecast: forecast, continuing: weather, after: now, through: end, unit: .hectopascals)

            #expect(sut.segments.flatMap(\.points).map(\.time) == expected, "seed \(seed)")
            #expect(sut.source == .forecast, "seed \(seed)")
        }
    }
}

/// The forecast's hours worked out the slow, obvious way: every forecast reading checked against
/// the latest weather hour, the hour holding now and the end.
private enum ReferenceForecast {
    static func times(weather: [PressureHistoryEntry], forecast: [PressureReading], now: Date, end: Date) -> [Date] {
        var latest: Date?
        for entry in weather where latest.map({ entry.timestamp > $0 }) ?? true {
            latest = entry.timestamp
        }
        var times: [Date] = []
        for reading in forecast where reading.source == .forecast && reading.timestamp < end {
            if let latest, reading.timestamp <= latest { continue }
            // Every forecast reading is on an hour, so one in the hour holding now is at or before it.
            if reading.timestamp <= now { continue }
            if !times.contains(reading.timestamp) {
                times.append(reading.timestamp)
            }
        }
        return times.sorted()
    }
}
