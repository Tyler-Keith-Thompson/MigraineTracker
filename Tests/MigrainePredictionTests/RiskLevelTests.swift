import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import MigrainePrediction

// A usual chance of a half: even odds. Twice them is a probability of two thirds (0.66 has odds of
// 1.94, 0.67 of 2.03, as two thirds itself rounds either way); four times, four fifths.
@Suite
struct RiskLevelTests {
    @Test func oddsBelowTwiceTheUsualAreLow() {
        let probability = 0.66
        let expected = RiskLevel.low

        let actual = RiskLevel(probability: probability, usualProbability: 0.5)

        #expect(actual == expected)
    }

    @Test func oddsOfTwiceTheUsualAreModerate() {
        let probability = 0.67
        let expected = RiskLevel.moderate

        let actual = RiskLevel(probability: probability, usualProbability: 0.5)

        #expect(actual == expected)
    }

    @Test func oddsJustBelowFourTimesTheUsualAreModerate() {
        let probability = 0.8.nextDown
        let expected = RiskLevel.moderate

        let actual = RiskLevel(probability: probability, usualProbability: 0.5)

        #expect(actual == expected)
    }

    @Test func oddsOfFourTimesTheUsualAreHigh() {
        let probability = 0.8
        let expected = RiskLevel.high

        let actual = RiskLevel(probability: probability, usualProbability: 0.5)

        #expect(actual == expected)
    }

    // Pairs whose odds' ratio is exactly the cut point in a double: a usual chance whose odds are half
    // a probability of 0.001's, and 0.5 against 0.2 (odds of 1 against a quarter). The cut point is
    // the higher level, the double just below it the lower.
    @Test(arguments: [
        (0.001, 0.000_500_250_125_062_531_2, RiskLevel.moderate, RiskLevel.low),
        (0.5, 0.2, .high, .moderate)
    ])
    func oddsOfExactlyACutPointAreTheHigherLevel(probability: Double, usual: Double, expected: RiskLevel, expectedBelow: RiskLevel) {
        let actual = RiskLevel(probability: probability, usualProbability: usual)
        let actualBelow = RiskLevel(probability: probability.nextDown, usualProbability: usual)

        #expect(actual == expected)
        #expect(actualBelow == expectedBelow)
    }

    @Test func theUsualChanceItselfIsLow() {
        let expected = RiskLevel.low

        let actual = RiskLevel(probability: 0.02, usualProbability: 0.02)

        #expect(actual == expected)
    }

    @Test func noChanceIsLowAndCertaintyIsHigh() {
        let expected = [RiskLevel.low, .high]

        let actual = [RiskLevel(probability: 0, usualProbability: 0.2), RiskLevel(probability: 1, usualProbability: 0.2)]

        #expect(actual == expected)
    }

    @Test(arguments: [(Double.nan, 0.2), (0.5, .nan), (0.5, 0), (0.5, 1), (1, 1)])
    func aProbabilityOrUsualChanceThatGivesNoRatioIsLow(probability: Double, usual: Double) {
        let expected = RiskLevel.low

        let actual = RiskLevel(probability: probability, usualProbability: usual)

        #expect(actual == expected)
    }

    // The watch reads the level by these names (WatchTransfer's PressureReport), and the stored model
    // keeps it by them.
    @Test func theLevelsKeepTheirNames() {
        let expected = ["low", "moderate", "high"]

        let actual = RiskLevel.allCases.map(\.rawValue)

        #expect(actual == expected)
    }

    // Against a naive reference: the probability the odds ratio of 2 and of 4 give for the usual
    // chance, compared directly.
    @Test("The level is the reference's comparison with the probabilities of twice and four times the usual odds", .tags(.randomized))
    func theLevelIsTheReferences() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let usual = generator.uniform(in: 0.001 ..< 0.9)
            let probability = generator.uniform(in: 0.0001 ..< 0.9999)
            func probabilityOf(ratio: Double) -> Double {
                let odds = ratio * usual / (1 - usual)
                return odds / (1 + odds)
            }
            // Away from the cut points, where rounding could tip either way.
            let cuts = [probabilityOf(ratio: 2), probabilityOf(ratio: 4)]
            guard cuts.allSatisfy({ abs($0 - probability) > 1e-9 }) else { return }
            let expected: RiskLevel = probability >= cuts[1] ? .high : probability >= cuts[0] ? .moderate : .low

            let actual = RiskLevel(probability: probability, usualProbability: usual)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
