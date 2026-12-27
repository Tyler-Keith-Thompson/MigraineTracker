import Foundation
import MigrainePrediction
import PressureTrend
import PressureUnits
import Testing
import WatchTransfer
@testable import WatchHomeFeature

// The legend's rows, worked out by hand: a hectopascal is 0.0295 inches of mercury and two are 0.0591.
@Suite
struct WatchLegendTests {
    @Test func inInchesOfMercuryEveryArrowSaysWhatSeparatesIt() {
        let expectedMarks: [WatchLegend.Row.Mark] = [.trend(.rising), .trend(.steady), .trend(.falling), .trend(.fallingFast)]
        let expectedTitles = ["Pressure rising", "Pressure steady", "Pressure falling", "Pressure falling fast"]
        let expectedDetails = [
            "Up about 0.03 inHg or more", "Moved less than about 0.03 inHg", "Down about 0.03 to 0.06 inHg", "Down about 0.06 inHg or more"
        ]
        let expectedLabels = [
            "Pressure rising: up about 0.03 inches of mercury or more",
            "Pressure steady: moved less than about 0.03 inches of mercury",
            "Pressure falling: down about 0.03 to 0.06 inches of mercury",
            "Pressure falling fast: down about 0.06 inches of mercury or more"
        ]

        let actual = WatchLegend(unit: .inchesOfMercury, locale: Locale(identifier: "en_US")).pressure

        #expect(actual.title == "Pressure, last 3 hours")
        #expect(actual.rows.map(\.mark) == expectedMarks)
        #expect(actual.rows.map(\.title) == expectedTitles)
        #expect(actual.rows.map(\.detail) == expectedDetails)
        #expect(actual.rows.map(\.accessibilityLabel) == expectedLabels)
    }

    @Test func inHectopascalsTheSizesAreWhole() {
        let expectedDetails = ["Up about 1 hPa or more", "Moved less than about 1 hPa", "Down about 1 to 2 hPa", "Down about 2 hPa or more"]
        let expectedLabels = [
            "Pressure rising: up about 1 hectopascal or more",
            "Pressure steady: moved less than about 1 hectopascal",
            "Pressure falling: down about 1 to 2 hectopascals",
            "Pressure falling fast: down about 2 hectopascals or more"
        ]

        let actual = WatchLegend(unit: .hectopascals, locale: Locale(identifier: "en_US")).pressure.rows

        #expect(actual.map(\.detail) == expectedDetails)
        #expect(actual.map(\.accessibilityLabel) == expectedLabels)
    }

    @Test func everyRiskLevelSaysHowFarFromUsualItIs() {
        let expectedTitles = ["Low risk", "Moderate risk", "High risk"]
        let expectedDetails = ["Less than 2 times your usual odds", "2 to 4 times your usual odds", "4 times your usual odds or more"]
        let expectedLabels = [
            "Low risk: less than 2 times your usual odds",
            "Moderate risk: 2 to 4 times your usual odds",
            "High risk: 4 times your usual odds or more"
        ]

        let actual = WatchLegend(unit: .inchesOfMercury, locale: Locale(identifier: "en_US")).risk

        #expect(actual.title == "Risk, next 24 hours")
        #expect(actual.rows.map(\.title) == expectedTitles)
        #expect(actual.rows.map(\.detail) == expectedDetails)
        #expect(actual.rows.map(\.accessibilityLabel) == expectedLabels)
    }

    @Test func theClockAndTheDashesComeLast() {
        let expectedMarks: [WatchLegend.Row.Mark] = [.staleWeather, .noReport]
        let expectedWords = ["The weather is over 3 hours old", "Nothing from your iPhone yet"]

        let actual = WatchLegend(unit: .inchesOfMercury, locale: Locale(identifier: "en_US")).others

        #expect(actual.map(\.mark) == expectedMarks)
        #expect(actual.map(\.title) == expectedWords)
        #expect(actual.map(\.accessibilityLabel) == expectedWords)
    }

    // Every symbol the screen or a face can draw, from the sources they draw from.
    @Test func theLegendHoldsEverySymbolOnceAndOnlyThePressureHasArrows() {
        let expected = PressureTendency.Trend.allCases.compactMap(\.symbolName) + RiskLevel.allCases.map(\.symbolName)
            + [PressureReport.staleSymbolName]
        let expectedArrows = PressureTendency.Trend.allCases.compactMap(\.symbolName)

        let legend = WatchLegend(unit: .inchesOfMercury, locale: Locale(identifier: "en_US"))
        let actual = (legend.pressure.rows + legend.risk.rows + legend.others).compactMap(\.mark.symbolName)

        #expect(actual == expected)
        #expect(Set(actual).count == actual.count)
        #expect(actual.filter { $0.contains("arrow") } == expectedArrows)
    }
}
