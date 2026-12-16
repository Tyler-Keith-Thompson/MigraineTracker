// Property tests against a naive reference: whatever readings are appended, in however many
// batches, a range gives back exactly the reference's filter of them by `DateInterval.contains`,
// oldest first. Each test is self-contained; see PressureHistoryStoreTests.swift.

import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing

@Suite("PressureHistory: properties", .timeLimit(.minutes(1)))
struct PressureHistoryPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)` (not `.fixedSeed`, which replays swift-property-based's own
    // generator and changes between its releases). Draws are append-only: a new field draws last.
    // Timestamps are whole seconds in a small span, so readings share moments and land on the
    // range's ends.
    @Test("A range gives back the readings inside it, oldest first", .tags(.randomized))
    func aRangeGivesBackTheReadingsInsideIt() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let batchCount = generator.integer(in: 0 ... 4)
            let batches = (0 ..< batchCount).map { _ in
                (0 ..< generator.integer(in: 0 ... 10)).map { _ in
                    PressureReading(
                        pressure: Measurement(value: generator.uniform(in: 80 ..< 110), unit: .kilopascals),
                        timestamp: Date(timeIntervalSince1970: Double(generator.integer(in: 0 ... 60))),
                        source: .barometer
                    )
                }
            }
            let interval = DateInterval(
                start: Date(timeIntervalSince1970: Double(generator.integer(in: 0 ... 60))),
                duration: Double(generator.integer(in: 0 ... 30))
            )
            let expected = batches.joined().filter { interval.contains($0.timestamp) }.sorted { $0.timestamp < $1.timestamp }

            await withTestContainer {
                Container.pressureHistoryStore.useProduction()

                let sut = Container.pressureHistoryStore()
                var actual: [PressureReading] = []
                do {
                    for batch in batches {
                        try await sut.append(batch).execute()
                    }
                    actual = try await sut.readings(in: interval).execute()
                } catch {
                    Issue.record(error, "seed \(seed)")
                }

                // Readings taken at the same moment come back in no set order, so the order is
                // pinned through the timestamps and the readings as a multiset.
                let byMomentThenPressure: (PressureReading, PressureReading) -> Bool = {
                    ($0.timestamp, $0.pressure.value) < ($1.timestamp, $1.pressure.value)
                }
                #expect(actual.map(\.timestamp) == expected.map(\.timestamp), "seed \(seed)")
                #expect(actual.sorted(by: byMomentThenPressure) == expected.sorted(by: byMomentThenPressure), "seed \(seed)")
            }
        }
    }
}
