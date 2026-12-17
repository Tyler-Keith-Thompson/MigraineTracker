// Property tests against a naive reference: whatever Health gives back, the service returns the
// other sources' headaches that started within the interval and record one, earliest first. Each
// test is self-contained; see HealthServiceHeadachesTests.swift for the hand-worked cases.

import Afluent
import DependencyInjection
import Foundation
import Generators
import HealthService
import MigraineLog
import MigraineTrackerTestSupport
import Mockable
import PropertyBased
import Sampling
import Testing

@Suite("HealthService: properties", .timeLimit(.minutes(1)))
struct HealthServicePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("Headaches read back are the other sources' within the interval, earliest first", .tags(.randomized))
    func headachesReadBackMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let severities = HeadacheSeverity.allCases
            let intervalStart = 1_797_300_000
            let interval = DateInterval(
                start: Date(timeIntervalSince1970: TimeInterval(intervalStart)),
                end: Date(timeIntervalSince1970: TimeInterval(intervalStart + 86_400))
            )
            // Distinct starts, a second apart at least, so the reference's order is the only one.
            let count = generator.integer(in: 0 ... 12)
            let offsets = Array(Set((0 ..< count).map { _ in generator.integer(in: -43_200 ... 129_600) })).sorted()
            var stored: [StoredHeadache] = []
            for offset in offsets {
                let start = Date(timeIntervalSince1970: TimeInterval(intervalStart + offset))
                stored.append(StoredHeadache(
                    start: start,
                    end: start.addingTimeInterval(TimeInterval(generator.integer(in: 0 ... 86_400))),
                    severity: severities[generator.integer(in: 0 ..< severities.count)],
                    isFromThisApp: generator.bernoulli(0.5)
                ))
            }
            generator.shuffle(&stored)
            let storedHeadaches = stored
            let expected = storedHeadaches
                .filter { !$0.isFromThisApp && $0.severity != .notPresent }
                .filter { $0.start >= interval.start && $0.start <= interval.end }
                .sorted { $0.start < $1.start }
                .map { Headache(start: $0.start, end: $0.end, severity: Self.reference($0.severity)) }

            try await withTestContainer {
                Container.healthService.useProduction()
                let store = MockHealthStore()
                given(store).isHealthDataAvailable.willReturn(true)
                given(store).headaches(in: .any).willReturn(storedHeadaches)
                Container.healthServiceStore.register { store }

                let sut = Container.healthService()
                let actual = try await sut.headaches(in: interval).execute()

                #expect(actual == expected, "seed \(seed)")
            }
        }
    }

    private static func reference(_ severity: HeadacheSeverity) -> MigraineEntry.Severity? {
        [.mild: .mild, .moderate: .moderate, .severe: .severe][severity]
    }
}
