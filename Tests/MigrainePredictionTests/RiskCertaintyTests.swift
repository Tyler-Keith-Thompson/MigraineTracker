import Testing
@testable import MigrainePrediction

// Intervals around even odds: from odds of 1/k to k the range is k², so the spreads just either side of 3, 6 and 12
// fall either side of the cut points.
@Suite
struct RiskCertaintyTests {
    @Test(arguments: [
        (1, RiskCertainty.strongPattern),
        (2.9999, .strongPattern),
        (3.0001, .someEvidence),
        (5.9999, .someEvidence),
        (6.0001, .earlySign),
        (11.9999, .earlySign),
        (12.0001, .tooEarlyToTell)
    ])
    func theIntervalsRangeOfOddsSaysHowSure(spread: Double, expected: RiskCertainty) {
        let odds = spread.squareRoot()
        let interval = (1 / (1 + odds)) ... (odds / (1 + odds))

        let actual = RiskCertainty(interval: interval)

        #expect(actual == expected)
    }

    // Pairs whose odds' ratio is exactly the cut point in a double: 0.25 to 0.5 is 1/3 to 1, 0.1 to
    // 0.4 is 1/9 to 2/3, 0.2 to 0.75 is 1/4 to 3. A cut point itself reads as the surer word, and
    // the next double up as the less sure one.
    @Test(arguments: [
        (0.25, 0.5, RiskCertainty.strongPattern, RiskCertainty.someEvidence),
        (0.1, 0.4, .someEvidence, .earlySign),
        (0.2, 0.75, .earlySign, .tooEarlyToTell)
    ])
    func aSpreadOfExactlyACutPointIsTheSurerWord(lower: Double, upper: Double, expected: RiskCertainty, expectedAbove: RiskCertainty) {
        let actual = RiskCertainty(interval: lower ... upper)
        let actualAbove = RiskCertainty(interval: lower ... upper.nextUp)

        #expect(actual == expected)
        #expect(actualAbove == expectedAbove)
    }

    @Test func aPointIsAStrongPattern() {
        let expected = RiskCertainty.strongPattern

        let actual = RiskCertainty(interval: 0.1 ... 0.1)

        #expect(actual == expected)
    }

    @Test(arguments: [0.0 ... 0.5, 0.5 ... 1, 0 ... 1, 0 ... 0, 1 ... 1])
    func anIntervalTouchingNoChanceOrCertaintyIsTooEarlyToTell(interval: ClosedRange<Double>) {
        let expected = RiskCertainty.tooEarlyToTell

        let actual = RiskCertainty(interval: interval)

        #expect(actual == expected)
    }

    @Test func theWordsRunFromTheLeastSureToTheMost() {
        let expected: [RiskCertainty] = [.tooEarlyToTell, .earlySign, .someEvidence, .strongPattern]

        let actual = RiskCertainty.allCases.sorted()

        #expect(actual == expected)
        #expect(RiskCertainty.tooEarlyToTell < .strongPattern)
        #expect(!(RiskCertainty.someEvidence < .earlySign))
    }

    @Test func theCertaintiesKeepTheirNames() {
        let expected = ["tooEarlyToTell", "earlySign", "someEvidence", "strongPattern"]

        let actual = RiskCertainty.allCases.map(\.rawValue)

        #expect(actual == expected)
    }
}
