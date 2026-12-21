import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import MigrainePrediction

// The kinds are strings here: the assessments know nothing of what a kind is.
@Suite
struct RiskAssessmentsTests {
    @Test func aKindAssessedGivesItsOwnAssessment() {
        let risk = RiskAssessment.risk(MigraineRisk(probability: 0.8, median: 0.8, interval: 0.8 ... 0.8, usualProbability: 0.4, migrainesLogged: 7))
        let sut = RiskAssessments<String>.assessed(["headache": risk, "migraine": .noRecentWeather])

        let actual = sut.assessment(of: "headache")

        #expect(actual == risk)
    }

    @Test func aKindNeverLoggedNeedsOneEntry() {
        let sut = RiskAssessments<String>.assessed(["headache": .noRecentWeather])
        let expected = RiskAssessment.insufficientData(.migraines(remaining: 1))

        let actual = sut.assessment(of: "migraine")

        #expect(actual == expected)
    }

    @Test func noKindsAssessedLeavesEveryKindNeedingOne() {
        let sut = RiskAssessments<String>.assessed([:])
        let expected = RiskAssessment.insufficientData(.migraines(remaining: 1))

        let actual = sut.assessment(of: "migraine")

        #expect(actual == expected)
        #expect(sut.byKind.isEmpty)
    }

    @Test func whenTheLogCannotBeReadEveryKindIsUnavailableAndNoneIsAssessed() {
        let sut = RiskAssessments<String>.unavailable
        let expected = RiskAssessment.unavailable

        let actual = sut.assessment(of: "migraine")

        #expect(actual == expected)
        #expect(sut.byKind.isEmpty)
    }

    @Test func eachKindAssessedIsInByKind() {
        let expected: [String: RiskAssessment] = ["headache": .noRecentWeather, "migraine": .insufficientData(.migraineHours)]

        let actual = RiskAssessments<String>.assessed(expected).byKind

        #expect(actual == expected)
    }

    // Against a naive reference: a lookup in the dictionary, one to go where it holds nothing.
    @Test("Each kind's assessment is the reference's lookup", .tags(.randomized))
    func eachKindsAssessmentIsTheReferencesLookup() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let choices: [RiskAssessment] = [
                .noRecentWeather, .unavailable, .insufficientData(.migraineHours), .insufficientData(.migraines(remaining: 2)),
                .risk(MigraineRisk(probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 5))
            ]
            var assessed: [Int: RiskAssessment] = [:]
            for kind in 0 ..< 6 where generator.bernoulli(0.5) {
                assessed[kind] = choices[generator.integer(in: 0 ... choices.count - 1)]
            }
            let sut = RiskAssessments<Int>.assessed(assessed)
            let expected = (0 ..< 6).map { assessed[$0] ?? .insufficientData(.migraines(remaining: 1)) }

            let actual = (0 ..< 6).map { sut.assessment(of: $0) }

            #expect(actual == expected)
        }
    }
}
