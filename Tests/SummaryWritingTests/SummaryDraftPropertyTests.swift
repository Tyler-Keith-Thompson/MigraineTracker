// Property tests against a naive reference: words that say the template's numbers in its order, each
// beside the same word, stand; reordered, repeated, added or dropped, they don't. Each test is
// self-contained; see SummaryDraftTests.swift for hand-worked cases.

import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import SummaryWriting

@Suite("SummaryDraft: properties", .timeLimit(.minutes(1)))
struct SummaryDraftPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. One to six numbers, whole or with two decimals, each before
    // "units"; the words shuffle them or not, repeat one or not, and add or drop one or not. The
    // reference: the words stand exactly when their numbers, in order, are the template's.
    @Test("Words stand exactly when they hold the template's numbers in its order", .tags(.randomized))
    func wordsStandExactlyWithTheTemplatesNumbersInOrder() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 1 ... 6)
            let numbers = (0 ..< count).map { _ in
                let whole = generator.integer(in: 0 ... 2_000)
                return generator.bernoulli(0.5) ? "\(whole)" : "\(whole).\(generator.integer(in: 10 ... 99))"
            }
            let template = numbers.map { "about \($0) units" }.joined(separator: ", ")
            var said = generator.bernoulli(0.5) ? generator.shuffled(numbers) : numbers
            if generator.bernoulli(0.3) {
                said.append(said[0])
            }
            let change = generator.integer(in: 0 ... 2)
            if change == 1 {
                said.append("\(generator.integer(in: 3_000 ... 4_000))")
            } else if change == 2 {
                said.removeAll { $0 == numbers[0] }
            }
            let words = said.map { "some \($0) units." }.joined(separator: " ")
            let expected = said == numbers
            let draft = SummaryDraft(facts: [], template: template)

            let actual = draft.accepts(words)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
