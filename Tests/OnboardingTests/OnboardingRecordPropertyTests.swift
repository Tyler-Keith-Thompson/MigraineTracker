// Property tests against a naive reference: however the pages are marked seen, in whatever batches,
// the record reads the union of every batch, and the unseen pages are the rest in the order of
// OnboardingPage.allCases.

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
    @Test("The record reads the union of every batch marked seen, and the rest as unseen in order", .tags(.randomized))
    func seenIsTheUnionOfTheBatches() async throws {
        let suiteName = "OnboardingRecordPropertyTests.marks.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            defaults.removePersistentDomain(forName: suiteName)
            var generator = Xoshiro256StarStar(seed: seed)
            let batchCount = generator.integer(in: 0 ... 3)
            var batches: [Set<OnboardingPage>] = []
            for _ in 0 ..< batchCount {
                var batch: Set<OnboardingPage> = []
                for page in OnboardingPage.allCases where generator.bernoulli(0.3) {
                    batch.insert(page)
                }
                batches.append(batch)
            }
            let finishedBefore = generator.bernoulli(0.5)
            if finishedBefore {
                defaults.set(true, forKey: "onboardingFinished")
            }
            var expectedSeen: Set<OnboardingPage> = finishedBefore ? OnboardingPage.firstOnboarding : []
            for batch in batches {
                expectedSeen.formUnion(batch)
            }
            var expectedUnseen: [OnboardingPage] = []
            for page in OnboardingPage.allCases where !expectedSeen.contains(page) {
                expectedUnseen.append(page)
            }

            let (actualSeen, actualUnseen) = withTestContainer {
                Container.onboardingDefaults.register { defaults }
                Container.onboardingRecord.useProduction()
                let sut = Container.onboardingRecord()
                for batch in batches {
                    sut.markSeen(batch)
                }
                return (sut.seenPages, sut.unseenPages)
            }

            #expect(actualSeen == expectedSeen, "seed \(seed)")
            #expect(actualUnseen == expectedUnseen, "seed \(seed)")
        }
    }
}
