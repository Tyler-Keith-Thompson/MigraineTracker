// Property tests against a naive reference: however many times the onboarding is marked finished,
// the record reads finished exactly when it was marked at least once.

import DependencyInjection
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import Onboarding

@Suite("OnboardingRecord: properties", .timeLimit(.minutes(1)))
struct OnboardingRecordPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("The record is finished exactly when it was marked at least once", .tags(.randomized))
    func finishedExactlyWhenMarked() async throws {
        let suiteName = "OnboardingRecordPropertyTests.marks.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            defaults.removePersistentDomain(forName: suiteName)
            var generator = Xoshiro256StarStar(seed: seed)
            let marks = generator.integer(in: 0 ... 3)
            let expected = marks > 0

            let actual = withTestContainer {
                Container.onboardingDefaults.register { defaults }
                Container.onboardingRecord.useProduction()
                let sut = Container.onboardingRecord()
                for _ in 0 ..< marks {
                    sut.markFinished()
                }
                return sut.isFinished
            }

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
