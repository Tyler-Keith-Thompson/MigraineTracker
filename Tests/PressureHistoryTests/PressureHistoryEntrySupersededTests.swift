import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing

// The entries every reader of the history starts from: no reading another supersedes, every summary.
// 1_797_206_400 is 2026-12-13T00:00:00Z, the start of a GMT hour.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryEntrySupersededTests {
    @Test func noEntriesLeaveNone() {
        let entries: [PressureHistoryEntry] = []

        let actual = entries.removingSuperseded()

        #expect(actual.isEmpty)
    }

    // The 15:00 estimate at 15:20, its settled reading at 16:05, a summary of the barometer's hour
    // and a barometer reading: the estimate alone goes, the rest stay in the order they came.
    @Test func aSupersededReadingGoesAndEverySummaryStays() {
        let hour = Date(timeIntervalSince1970: 1_797_206_400)
        let estimate = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: hour,
            source: .weather,
            retrievedAt: hour.addingTimeInterval(20 * 60)
        ))
        let settled = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_012.1, unit: .hectopascals),
            timestamp: hour,
            source: .weather,
            retrievedAt: hour.addingTimeInterval(65 * 60)
        ))
        let summary = PressureHistoryEntry.hourly(HourlyPressure(
            start: hour,
            mean: Measurement(value: 99.0, unit: .kilopascals),
            minimum: Measurement(value: 98.9, unit: .kilopascals),
            maximum: Measurement(value: 99.1, unit: .kilopascals),
            count: 12,
            source: .barometer,
            location: nil
        ))
        let barometer = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 99.0, unit: .kilopascals),
            timestamp: hour,
            source: .barometer
        ))
        let expected = [summary, settled, barometer]

        let actual = [summary, estimate, settled, barometer].removingSuperseded()

        #expect(actual == expected)
    }

    // A naive reference: an entry stays unless it is a reading another entry's reading supersedes.
    @Test("removingSuperseded keeps exactly the entries no reading supersedes, in order", .tags(.randomized))
    func removingSupersededMatchesTheNaiveReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 12)
            let entries = (0 ..< count).map { _ -> PressureHistoryEntry in
                let hour = Date(timeIntervalSince1970: 1_797_206_400 + 3_600 * TimeInterval(generator.integer(in: 0 ... 2)))
                let pressure = Measurement(value: generator.uniform(in: 99 ..< 103), unit: UnitPressure.kilopascals)
                guard generator.bernoulli(0.8) else {
                    return .hourly(HourlyPressure(
                        start: hour,
                        mean: pressure,
                        minimum: pressure,
                        maximum: pressure,
                        count: 1,
                        source: .barometer,
                        location: nil
                    ))
                }
                let retrieval: TimeInterval? = generator.bernoulli(0.25) ? nil : 900 * TimeInterval(generator.integer(in: 0 ... 8))
                return .reading(PressureReading(
                    pressure: pressure,
                    timestamp: hour,
                    source: generator.bernoulli(0.8) ? .weather : .barometer,
                    retrievedAt: retrieval.map { hour.addingTimeInterval($0) }
                ))
            }
            func isSuperseded(_ entry: PressureHistoryEntry) -> Bool {
                guard case .reading(let reading) = entry else { return false }
                return entries.contains { other in
                    guard case .reading(let superseding) = other else { return false }
                    return superseding.supersedes(reading)
                }
            }
            let expected = entries.filter { !isSuperseded($0) }

            let actual = entries.removingSuperseded()

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
