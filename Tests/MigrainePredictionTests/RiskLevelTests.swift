import Testing
@testable import MigrainePrediction

@Suite
struct RiskLevelTests {
    @Test func aProbabilityJustBelowAHalfIsLow() {
        let probability = 0.5.nextDown
        let expected = RiskLevel.low

        let actual = RiskLevel(probability: probability)

        #expect(actual == expected)
    }

    @Test func aProbabilityOfAHalfIsModerate() {
        let probability = 0.5
        let expected = RiskLevel.moderate

        let actual = RiskLevel(probability: probability)

        #expect(actual == expected)
    }

    @Test func aProbabilityJustBelowThreeQuartersIsModerate() {
        let probability = 0.75.nextDown
        let expected = RiskLevel.moderate

        let actual = RiskLevel(probability: probability)

        #expect(actual == expected)
    }

    @Test func aProbabilityOfThreeQuartersIsHigh() {
        let probability = 0.75
        let expected = RiskLevel.high

        let actual = RiskLevel(probability: probability)

        #expect(actual == expected)
    }

    @Test func noChanceIsLowAndCertaintyIsHigh() {
        let expected = [RiskLevel.low, .high]

        let actual = [RiskLevel(probability: 0), RiskLevel(probability: 1)]

        #expect(actual == expected)
    }

    @Test func aProbabilityThatIsNotANumberIsLow() {
        let probability = Double.nan
        let expected = RiskLevel.low

        let actual = RiskLevel(probability: probability)

        #expect(actual == expected)
    }

    // The watch reads the level by these names (WatchTransfer's PressureReport), and the stored model
    // keeps it by them.
    @Test func theLevelsKeepTheirNames() {
        let expected = ["low", "moderate", "high"]

        let actual = RiskLevel.allCases.map(\.rawValue)

        #expect(actual == expected)
    }
}
