import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureTrend
import PropertyBased
import Sampling
import Testing
@testable import HomeFeature

// The readings the home screen works the trend out from, folded as the screen folds them: the first
// reading, a read of the history started and answered, then the readings after it.
@Suite(.timeLimit(.minutes(1)))
struct RecentReadingsTests {
    // PressureTendency measures the day from the newest weather reading, here half an hour before the
    // barometer's, so it looks for a reading from 24 h 30 min before the barometer's, give or take
    // half an hour. The one here, 24 h 50 min before, is older than 24 h 30 min before the newest
    // reading of any source.
    @Test func aReadingNearADayBeforeTheNewestWeatherReadingCountsFromTheHistory() throws {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let barometer = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .barometer)
        let history = [
            PressureReading(
                pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-(24 * 3_600 + 50 * 60)),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-(3 * 3_600 + 30 * 60)),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_014.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-30 * 60),
                source: .weather
            )
        ]
        let expected = Measurement(value: -6.0, unit: UnitPressure.hectopascals)

        let sut = RecentReadings(barometer).readingHistory(at: 0).merging(history)

        let actual = try #require(sut.tendency.twentyFourHourChange)
        #expect(actual == expected)
    }

    // As above, with the readings kept in memory: the barometer's reading comes ten minutes after the
    // first, and the newest weather reading, twenty minutes before the first, is half an hour before
    // it. The reading from 24 h 45 min before the first is 24 h 55 min before the newest reading.
    @Test func aReadingNearADayBeforeTheNewestWeatherReadingStaysAsReadingsArrive() throws {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let first = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .barometer)
        let history = [
            PressureReading(
                pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-(24 * 3_600 + 45 * 60)),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-(3 * 3_600 + 20 * 60)),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_014.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-20 * 60),
                source: .weather
            )
        ]
        let later = PressureReading(
            pressure: Measurement(value: 1_012.0, unit: .hectopascals),
            timestamp: now.addingTimeInterval(10 * 60),
            source: .barometer
        )
        let expected = Measurement(value: -6.0, unit: UnitPressure.hectopascals)

        let sut = RecentReadings(first).readingHistory(at: 0).merging(history).adding(later)

        let actual = try #require(sut.tendency.twentyFourHourChange)
        #expect(actual == expected)
    }

    @Test func theFirstReadingNeedsTheHistory() {
        let reading = PressureReading(
            pressure: Measurement(value: 1_013.0, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_200),
            source: .barometer
        )

        let sut = RecentReadings(reading)

        #expect(sut.needsHistory)
    }

    @Test func whileTheHistoryIsBeingReadItIsNotNeeded() {
        let reading = PressureReading(
            pressure: Measurement(value: 1_013.0, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_200),
            source: .barometer
        )

        let sut = RecentReadings(reading).readingHistory(at: 0)

        #expect(!sut.needsHistory)
    }

    @Test func aHistoryReadIsNotNeededOnceItHasBeenRead() {
        let reading = PressureReading(
            pressure: Measurement(value: 1_013.0, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_200),
            source: .barometer
        )

        let sut = RecentReadings(reading).readingHistory(at: 0).merging([])

        #expect(!sut.needsHistory)
    }

    @Test func aFailedHistoryReadIsNeededOnceMore() {
        let reading = PressureReading(
            pressure: Measurement(value: 1_013.0, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_200),
            source: .barometer
        )

        let sut = RecentReadings(reading).readingHistory(at: 0).merging(nil)

        #expect(sut.needsHistory)
    }

    @Test func afterTwoFailedHistoryReadsTheHistoryIsNotNeeded() {
        let reading = PressureReading(
            pressure: Measurement(value: 1_013.0, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_200),
            source: .barometer
        )

        let sut = RecentReadings(reading).readingHistory(at: 0).merging(nil).readingHistory(at: 0).merging(nil)

        #expect(!sut.needsHistory)
    }

    @Test func aFailedHistoryReadLeavesTheTrendFromTheReadingsAlone() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let reading = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .weather)
        let expected = PressureTendency(readings: [reading], at: now)

        let sut = RecentReadings(reading).readingHistory(at: 0).merging(nil)

        #expect(sut.tendency == expected)
    }

    @Test func theHistoryIsReadForTheTwentyFiveHoursBeforeAReading() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let reading = PressureReading(pressure: Measurement(value: 1_013.0, unit: .hectopascals), timestamp: now, source: .barometer)
        let expected = DateInterval(start: now.addingTimeInterval(-25 * 3_600), end: now)

        let actual = RecentReadings.historySpan(before: reading.timestamp)

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Timestamps fall on
    // five-minute steps, so readings sit exactly half an hour from the times the trend asks for and
    // exactly at the edge of the span; live readings come up to two hours apart, so the oldest fall
    // out of it, and the history's answer arrives after any of them.
    @Test("Folding readings as the screen does gives the trend of every reading", .tags(.randomized))
    func foldingGivesTheTrendOfEveryReading() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let start = Date(timeIntervalSince1970: 1_797_349_200)
            func reading(at timestamp: Date) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 1_990 ... 2_050)) / 2, unit: .hectopascals),
                    timestamp: timestamp,
                    source: generator.bernoulli(0.5) ? .weather : .barometer
                )
            }
            let first = reading(at: start)
            let history = (0 ..< generator.integer(in: 0 ... 40)).map { _ in
                reading(at: start.addingTimeInterval(-Double(generator.integer(in: 0 ... 312)) * 300))
            }
            var timestamp = start
            var live: [PressureReading] = []
            for _ in 0 ..< generator.integer(in: 0 ... 12) {
                timestamp = timestamp.addingTimeInterval(Double(generator.integer(in: 0 ... 24)) * 300)
                live.append(reading(at: timestamp))
            }
            let answeredAfter = generator.integer(in: 0 ... live.count)
            let newest = live.last ?? first
            let expected = PressureTendency(
                readings: ([first] + history + live).filter { $0.source == .weather },
                at: newest.timestamp
            )

            var sut = RecentReadings(first).readingHistory(at: 0)
            for (index, later) in live.enumerated() {
                if index == answeredAfter {
                    sut = sut.merging(history)
                }
                sut = sut.adding(later)
            }
            if answeredAfter == live.count {
                sut = sut.merging(history)
            }

            #expect(sut.tendency == expected, "seed \(seed)")
        }
    }
}
