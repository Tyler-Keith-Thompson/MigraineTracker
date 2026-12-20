// How sure a pattern is, at the edges of each rule. Each test is self-contained.

import Testing
@testable import InsightsModule

@Suite("InsightsModule: how sure a pattern is")
struct CertaintyTests {
    @Test func twentyEpisodesAndALowerEndOfTwoAreAStrongPattern() {
        let oddsRatio = ConditionalOddsRatio(estimate: 5, lowerBound: 2, upperBound: 100, pValue: 0.001)
        let expected = Certainty.strongPattern

        let actual = Certainty(episodes: 20, oddsRatio: oddsRatio)

        #expect(actual == expected)
    }

    // Short of a strong pattern by one episode, and some evidence however wide the interval.
    @Test func nineteenEpisodesWithALowerEndOfTwoAreSomeEvidence() {
        let oddsRatio = ConditionalOddsRatio(estimate: 5, lowerBound: 2, upperBound: 100, pValue: 0.001)
        let expected = Certainty.someEvidence

        let actual = Certainty(episodes: 19, oddsRatio: oddsRatio)

        #expect(actual == expected)
    }

    @Test func aLowerEndJustUnderTwoIsNoStrongPattern() {
        let oddsRatio = ConditionalOddsRatio(estimate: 4, lowerBound: 1.99, upperBound: 8, pValue: 0.001)
        let expected = Certainty.someEvidence

        let actual = Certainty(episodes: 40, oddsRatio: oddsRatio)

        #expect(actual == expected)
    }

    @Test func tenEpisodesAndALowerEndAboveOneAreSomeEvidence() {
        let oddsRatio = ConditionalOddsRatio(estimate: 3, lowerBound: 1.001, upperBound: 15, pValue: 0.02)
        let expected = Certainty.someEvidence

        let actual = Certainty(episodes: 10, oddsRatio: oddsRatio)

        #expect(actual == expected)
    }

    @Test func nineEpisodesAreAnEarlySign() {
        let oddsRatio = ConditionalOddsRatio(estimate: 3, lowerBound: 1.5, upperBound: 15, pValue: 0.01)
        let expected = Certainty.earlySign

        let actual = Certainty(episodes: 9, oddsRatio: oddsRatio)

        #expect(actual == expected)
    }

    // The width of the interval doesn't count: an upper end a thousand times the lower is still some
    // evidence.
    @Test func aWideIntervalIsStillSomeEvidence() {
        let oddsRatio = ConditionalOddsRatio(estimate: 30, lowerBound: 1.5, upperBound: 1_500, pValue: 0.01)
        let expected = Certainty.someEvidence

        let actual = Certainty(episodes: 10, oddsRatio: oddsRatio)

        #expect(actual == expected)
    }

    // An interval reaching down to 1 says the event may make no difference.
    @Test func aLowerEndOfOneIsAnEarlySign() {
        let oddsRatio = ConditionalOddsRatio(estimate: 2, lowerBound: 1, upperBound: 4, pValue: 0.04)
        let expected = Certainty.earlySign

        let actual = Certainty(episodes: 30, oddsRatio: oddsRatio)

        #expect(actual == expected)
    }

    @Test func anInfiniteUpperEndIsSomeEvidenceFromTenEpisodes() {
        let oddsRatio = ConditionalOddsRatio(estimate: .infinity, lowerBound: 1.5, upperBound: .infinity, pValue: 0.001)
        let expected = Certainty.someEvidence

        let actual = Certainty(episodes: 15, oddsRatio: oddsRatio)

        #expect(actual == expected)
    }

    // The patterns are sorted by this order, the surest first; an early look's, too early to tell,
    // is below every pattern's.
    @Test func certaintiesAreOrderedFromTheLeastSureToTheMost() {
        let expected: [Certainty] = [.tooEarlyToTell, .earlySign, .someEvidence, .strongPattern]

        let actual = [Certainty.strongPattern, .earlySign, .tooEarlyToTell, .someEvidence].sorted()

        #expect(actual == expected)
    }
}
