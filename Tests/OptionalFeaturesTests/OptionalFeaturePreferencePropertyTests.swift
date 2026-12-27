// A property test against a naive reference: however the features are turned on and off, the
// preference reads what a set given the same changes holds.

import DependencyInjection
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import OptionalFeatures

@Suite("OptionalFeaturePreference: properties", .timeLimit(.minutes(1)))
struct OptionalFeaturePreferencePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("The features on are those a set given the same changes holds", .tags(.randomized))
    func turnedOnFollowsEveryChange() async throws {
        let suiteName = "OptionalFeaturePreferencePropertyTests.changes.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            defaults.removePersistentDomain(forName: suiteName)
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 6)
            var changes: [(feature: OptionalFeature, isOn: Bool)] = []
            for _ in 0 ..< count {
                let feature = OptionalFeature.allCases[generator.integer(in: 0 ... OptionalFeature.allCases.count - 1)]
                changes.append((feature, generator.bernoulli(0.5)))
            }
            var expected: Set<OptionalFeature> = []
            for change in changes {
                if change.isOn { expected.insert(change.feature) } else { expected.remove(change.feature) }
            }

            let actual = withTestContainer {
                Container.optionalFeatureDefaults.register { defaults }
                Container.optionalFeaturePreference.useProduction()
                let sut = Container.optionalFeaturePreference()
                for change in changes {
                    if change.isOn { sut.turnOn(change.feature) } else { sut.turnOff(change.feature) }
                }
                return sut.turnedOn
            }

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
