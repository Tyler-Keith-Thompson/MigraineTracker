// The odds ratio, its interval and its p-value against values worked out apart from it: matched
// pairs, where the exact interval is the Clopper-Pearson interval of a binomial moved to odds, and
// sets of one episode and several controls, worked out by hand or by an independent bisection over
// the same exact distribution. Each test is self-contained.

import Foundation
import Testing
@testable import InsightsModule

@Suite("InsightsModule: the conditional odds ratio", .timeLimit(.minutes(1)))
struct ConditionalOddsRatioTests {
    // Of 9 discordant pairs, 7 had the event before the episode alone: the estimate is 7/2, the
    // p-value P(Binomial(9, 1/2) ≥ 7) = 46/512, and the interval Clopper-Pearson's [0.3999, 0.9719]
    // for 7 of 9, as odds p/(1-p).
    @Test func matchedPairsGiveMcNemarsEstimateAndTheClopperPearsonInterval() throws {
        let sets = Array(repeating: MatchedSet(caseExposed: true, controls: 1, exposedControls: 0), count: 7)
            + Array(repeating: MatchedSet(caseExposed: false, controls: 1, exposedControls: 1), count: 2)
        let expectedEstimate = 3.5
        let expectedLower = 0.666_406_78
        let expectedUpper = 34.530_323
        let expectedPValue = 46.0 / 512

        let actual = try ConditionalOddsRatio(sets: sets)

        #expect(abs(actual.estimate - expectedEstimate) < 1e-9)
        #expect(abs(actual.lowerBound - expectedLower) < 1e-6)
        #expect(abs(actual.upperBound - expectedUpper) < 1e-4)
        #expect(abs(actual.pValue - expectedPValue) < 1e-12)
    }

    // Five episodes, each with four unexposed controls and the event before it: the p-value is
    // (1/5)^5, the estimate infinite, and the lower end solves (ψ/(ψ+4))^5 = 0.025, so
    // ψ = 4·0.025^(1/5) / (1 − 0.025^(1/5)).
    @Test func everyEpisodeExposedAndNoControlGivesAnInfiniteEstimateAndAClosedFormLowerEnd() throws {
        let sets = Array(repeating: MatchedSet(caseExposed: true, controls: 4, exposedControls: 0), count: 5)
        let root: Double = pow(0.025, 0.2)
        let expectedLower = 4 * root / (1 - root)
        let expectedPValue: Double = pow(0.2, 5)

        let actual = try ConditionalOddsRatio(sets: sets)

        #expect(actual.estimate == .infinity)
        #expect(actual.upperBound == .infinity)
        #expect(abs(actual.lowerBound - expectedLower) < 1e-9)
        #expect(abs(actual.pValue - expectedPValue) < 1e-15)
    }

    // Sets of every size, one exposed throughout (left out as uninformative): the values of an
    // independent bisection over the same exact distribution.
    @Test func setsOfDifferentSizesMatchAnIndependentReference() throws {
        let sets = [
            MatchedSet(caseExposed: true, controls: 4, exposedControls: 1),
            MatchedSet(caseExposed: true, controls: 4, exposedControls: 0),
            MatchedSet(caseExposed: false, controls: 4, exposedControls: 1),
            MatchedSet(caseExposed: true, controls: 8, exposedControls: 2),
            MatchedSet(caseExposed: true, controls: 3, exposedControls: 0),
            MatchedSet(caseExposed: false, controls: 2, exposedControls: 2),
            MatchedSet(caseExposed: true, controls: 4, exposedControls: 4)
        ]
        let expectedEstimate = 4.495_859_71
        let expectedLower = 0.576_307_74
        let expectedUpper = 53.442_825
        let expectedPValue = 0.093_111_111_111

        let actual = try ConditionalOddsRatio(sets: sets)

        #expect(abs(actual.estimate - expectedEstimate) < 1e-6)
        #expect(abs(actual.lowerBound - expectedLower) < 1e-6)
        #expect(abs(actual.upperBound - expectedUpper) < 1e-4)
        #expect(abs(actual.pValue - expectedPValue) < 1e-9)
    }

    // No episode exposed, though some controls were: the estimate and the lower end are 0 and the
    // p-value 1; the upper end solves (4/(ψ+4))^5 = 0.025.
    @Test func noEpisodeExposedGivesAZeroEstimateAndAPValueOfOne() throws {
        let sets = Array(repeating: MatchedSet(caseExposed: false, controls: 4, exposedControls: 1), count: 5)
        let root: Double = pow(0.025, 0.2)
        let expectedUpper = 4 * (1 - root) / root

        let actual = try ConditionalOddsRatio(sets: sets)

        #expect(actual.estimate == 0)
        #expect(actual.lowerBound == 0)
        #expect(abs(actual.upperBound - expectedUpper) < 1e-9)
        #expect(abs(actual.pValue - 1) < 1e-12)
    }

    // Every control exposed as well as every episode: no set says anything.
    @Test func controlsAllExposedLeaveNothingKnown() throws {
        let sets = Array(repeating: MatchedSet(caseExposed: true, controls: 8, exposedControls: 8), count: 6)
        let expected = ConditionalOddsRatio(estimate: 1, lowerBound: 0, upperBound: .infinity, pValue: 1)

        let actual = try ConditionalOddsRatio(sets: sets)

        #expect(actual == expected)
    }

    @Test func noSetsLeaveNothingKnown() throws {
        let expected = ConditionalOddsRatio(estimate: 1, lowerBound: 0, upperBound: .infinity, pValue: 1)

        let actual = try ConditionalOddsRatio(sets: [])

        #expect(actual == expected)
    }

    // A set with no control compares the episode with nothing, so it says nothing even when exposed.
    @Test func aSetWithNoControlsIsLeftOut() throws {
        let sets = [MatchedSet(caseExposed: true, controls: 0, exposedControls: 0)]
        let expected = ConditionalOddsRatio(estimate: 1, lowerBound: 0, upperBound: .infinity, pValue: 1)

        let actual = try ConditionalOddsRatio(sets: sets)

        #expect(actual == expected)
    }

    // One informative set alone, its episode exposed and one of its two controls: p = 2/3.
    @Test func oneSetGivesTheShareOfItsExposedMembers() throws {
        let sets = [MatchedSet(caseExposed: true, controls: 2, exposedControls: 1)]
        let expectedPValue = 2.0 / 3

        let actual = try ConditionalOddsRatio(sets: sets)

        #expect(abs(actual.pValue - expectedPValue) < 1e-12)
        #expect(actual.estimate == .infinity)
    }

    // A search whose task is cancelled stops at its first check rather than running to the end.
    @Test func aCancelledTaskStopsTheSearch() async {
        let sets = Array(repeating: MatchedSet(caseExposed: true, controls: 1, exposedControls: 0), count: 7)
            + Array(repeating: MatchedSet(caseExposed: false, controls: 1, exposedControls: 1), count: 2)

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try ConditionalOddsRatio(sets: sets)
        }

        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }
}
