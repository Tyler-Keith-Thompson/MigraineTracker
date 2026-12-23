import Foundation
import MigraineLog
import MigrainePrediction
import Testing
import WatchTransfer
@testable import WatchHomeFeature

// The risk badge's words and symbol for each level the iPhone's report can carry, naming the kind
// the report names, worked out by hand.
@Suite
struct WatchRiskLabelTests {
    @Test func aReportWithoutARiskShowsNoBadge() {
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800),
            threeHourChange: nil,
            unit: .hectopascals
        )

        let actual = WatchRiskLabel(report)

        #expect(actual == nil)
    }

    @Test(arguments: [
        (RiskLevel.low, "Low migraine risk", "checkmark.circle"),
        (.moderate, "Moderate migraine risk", "exclamationmark.circle"),
        (.high, "High migraine risk", "exclamationmark.triangle.fill")
    ])
    func eachLevelHasItsWordsAndASymbolOfItsOwn(level: RiskLevel, expectedTitle: String, expectedSymbol: String) throws {
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800),
            threeHourChange: nil,
            unit: .hectopascals,
            risk: level
        )
        let expectedLabel = "\(expectedTitle) for the next 24 hours"

        let actual = try #require(WatchRiskLabel(report))

        #expect(actual.level == level)
        #expect(actual.title == expectedTitle)
        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    @Test func theBadgeNamesTheKindTheReportNames() throws {
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800),
            threeHourChange: nil,
            unit: .hectopascals,
            risk: .moderate,
            mainKind: .jointPain(nil)
        )
        let expectedTitle = "Moderate joint pain risk"

        let actual = try #require(WatchRiskLabel(report))

        #expect(actual.title == expectedTitle)
    }
}
