import Testing
@testable import MigrainePrediction

@Suite
struct RiskLevelSymbolTests {
    @Test(arguments: [
        (RiskLevel.low, "checkmark.circle", "Low"),
        (.moderate, "exclamationmark.circle", "Moderate"),
        (.high, "exclamationmark.triangle.fill", "High")
    ])
    func aLevelHasASymbolAndAWord(level: RiskLevel, symbolName: String, word: String) {
        #expect(level.symbolName == symbolName)
        #expect(level.word == word)
    }

    // An arrow is always the pressure (PressureTrend).
    @Test func everyLevelDiffersByItsSymbolAndItsWordAndNoneIsAnArrow() {
        let levels = RiskLevel.allCases

        #expect(Set(levels.map(\.symbolName)).count == levels.count)
        #expect(Set(levels.map(\.word)).count == levels.count)
        #expect(!levels.contains { $0.symbolName.contains("arrow") })
    }
}
