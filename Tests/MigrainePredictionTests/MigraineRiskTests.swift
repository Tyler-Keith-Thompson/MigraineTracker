import Foundation
import Testing
@testable import MigrainePrediction

@Suite
struct MigraineRiskTests {
    // Odds of 1 against a usual chance of a fifth, odds of a quarter: four times, high. The interval
    // from 0.4 to 0.6 spans odds of 2/3 to 3/2, a range of 2.25: a strong pattern.
    @Test func aRisksLevelAndCertaintyComeFromItsProbabilityUsualChanceAndInterval() {
        let expectedLevel = RiskLevel.high
        let expectedCertainty = RiskCertainty.strongPattern

        let actual = MigraineRisk(probability: 0.5, median: 0.5, interval: 0.4 ... 0.6, usualProbability: 0.2, migrainesLogged: 3)

        #expect(actual.level == expectedLevel)
        #expect(actual.certainty == expectedCertainty)
    }

    // A mean of a half pulled up by a wide interval, its median a tenth: against a usual fifth the
    // median's odds are under half the usual ones, low, though the mean's are four times, high.
    @Test func aRisksLevelReadsItsMedianNotItsMean() {
        let expectedLevel = RiskLevel.low
        let expectedMedian = 0.1
        let expectedProbability = 0.5

        let actual = MigraineRisk(probability: 0.5, median: 0.1, interval: 0.01 ... 0.99, usualProbability: 0.2, migrainesLogged: 1)

        #expect(actual.level == expectedLevel)
        #expect(actual.median == expectedMedian)
        #expect(actual.probability == expectedProbability)
    }

    @Test func aRiskKeepsWhatItWasGiven() {
        let expected = (probability: 0.05, interval: 0.01 ... 0.2, usual: 0.03, migraines: 2)

        let actual = MigraineRisk(probability: 0.05, median: 0.05, interval: 0.01 ... 0.2, usualProbability: 0.03, migrainesLogged: 2)

        #expect(actual.probability == expected.probability)
        #expect(actual.interval == expected.interval)
        #expect(actual.usualProbability == expected.usual)
        #expect(actual.migrainesLogged == expected.migraines)
        #expect(actual.level == .low)
        #expect(actual.certainty == .tooEarlyToTell)
    }

    @Test func aRiskComparesNothingUnlessGivenAMatch() {
        let expected = MigraineMatch.cannotCompareYet

        let actual = MigraineRisk(probability: 0.05, median: 0.05, interval: 0.01 ... 0.2, usualProbability: 0.03, migrainesLogged: 2).match

        #expect(actual == expected)
    }

    // Three features both windows hold, now and the episode alike, and four ordinary days apart from
    // both: now is nearer than every one of them, so the episode matches.
    @Test func matchingKeepsTheRiskAndGivesItTheMatch() throws {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let days: [[Double?]] = [[1, 2, 3], [-1, -2, -3], [2, 1, -2], [-2, 2, 1]]
        let episode = try #require(EpisodeMatch(start: start, values: [0, 0, 0], now: [0, 0, 0], ordinaryDays: days))
        let expectedMatch = MigraineMatch.compared(MatchComparison(episodes: [episode]))
        let sut = MigraineRisk(probability: 0.05, median: 0.05, interval: 0.01 ... 0.2, usualProbability: 0.03, migrainesLogged: 2)

        let actual = sut.matching(expectedMatch)

        #expect(actual.match == expectedMatch)
        #expect(actual.match.matches == [episode])
        #expect(actual.probability == sut.probability)
        #expect(actual.interval == sut.interval)
        #expect(actual.usualProbability == sut.usualProbability)
        #expect(actual.migrainesLogged == sut.migrainesLogged)
        #expect(actual.level == sut.level)
        #expect(actual.certainty == sut.certainty)
    }

    @Test func noEpisodeComparedMatchesNone() {
        let actual = MigraineMatch.cannotCompareYet.matches

        #expect(actual.isEmpty)
    }
}
