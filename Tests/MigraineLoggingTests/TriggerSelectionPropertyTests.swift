// Property tests: any run of choices, each saved or refused, leaves the selection and the log where
// a plain reference does. See TriggerSelectionTests.swift for hand-worked cases.

import Afluent
import DependencyInjection
import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import Mockable
import PropertyBased
import Sampling
import Testing
@testable import MigraineLogging

@Suite("MigraineLogging: trigger selection properties", .timeLimit(.minutes(1)))
struct TriggerSelectionPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Each step toggles a drawn trigger in what the toggles show,
    // as a tap does, and its save is refused by a coin, by a mock log of its own. The reference: the
    // entry's triggers are the last ones saved, and the selection failed when the last save did.
    @Test("Choices saved or refused leave what the reference does", .tags(.randomized))
    func choicesSavedOrRefusedLeaveWhatTheReferenceDoes() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let steps = (0 ..< generator.integer(in: 0 ... 12)).map { _ in
                (trigger: Trigger.allCases[generator.integer(in: 0 ... 7)], refused: generator.bernoulli(0.3))
            }
            var expectedTriggers = Triggers()
            var expectedFailed = false
            for step in steps {
                if step.refused {
                    expectedFailed = true
                } else {
                    expectedTriggers = expectedTriggers.toggling(step.trigger)
                    expectedFailed = false
                }
            }
            var sut = TriggerSelection.saved(entry)

            for step in steps {
                let log = MockMigraineLogStore()
                let refused = step.refused
                given(log).updateTriggers(of: .any, to: .any).willProduce { _, _ in
                    DeferredTask {
                        if refused { throw MigraineLogError.cannotSave }
                    }.eraseToAnyUnitOfWork()
                }
                let started = sut.choosing(sut.shown.toggling(step.trigger))
                sut = await started.outcome(log: log) ?? started
            }

            #expect(sut.entry == entry.replacingTriggers(with: expectedTriggers), "seed \(seed)")
            #expect(sut.failed == expectedFailed, "seed \(seed)")
            #expect(!sut.isSaving, "seed \(seed)")
        }
    }
}
