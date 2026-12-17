import Foundation
import MigrainePrediction
import PressureUnits
import Testing
@testable import HomeFeature

@Suite
struct MigraineRiskLabelTests {
    @Test func withFewerThanFiveMigrainesTheLabelSaysTheGeneralRuleDecidesAndWhatItIs() {
        let risk = MigraineRisk(level: .high, basis: .pressureDropRule, migrainesLogged: 4)
        let expectedSymbol: String? = "exclamationmark.triangle.fill"
        let expectedTitle = "High migraine risk"
        let expectedDetails = [
            "For the next 24 hours.",
            "A general rule decides until you've logged 5 migraines: a drop of 6 hPa or more in a day means high risk. You've logged 4 migraines."
        ]
        let expectedAccessibilityLabel = "High migraine risk for the next 24 hours. A general rule decides until you've logged 5 migraines: "
            + "a drop of 6 hectopascals or more in a day means high risk. You've logged 4 migraines."

        let actual = MigraineRiskLabel(risk, in: .hectopascals, locale: Locale(identifier: "en_US"))

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    // 6 hPa is 0.177 inHg, written to the unit's two places.
    @Test func theRulesDropShowsInInchesOfMercuryForAPersonWhoReadsThem() {
        let risk = MigraineRisk(level: .low, basis: .pressureDropRule, migrainesLogged: 0)
        let expectedDetail = "A general rule decides until you've logged 5 migraines: a drop of 0.18 inHg or more in a day means high risk. "
            + "You've logged 0 migraines."

        let actual = MigraineRiskLabel(risk, in: .inchesOfMercury, locale: Locale(identifier: "en_US")).details.last

        #expect(actual == expectedDetail)
    }

    @Test func oneMigraineLoggedIsSaidInTheSingular() {
        let risk = MigraineRisk(level: .low, basis: .pressureDropRule, migrainesLogged: 1)
        let expectedDetail = "A general rule decides until you've logged 5 migraines: a drop of 6 hPa or more in a day means high risk. "
            + "You've logged 1 migraine."

        let actual = MigraineRiskLabel(risk, in: .hectopascals, locale: Locale(identifier: "en_US")).details.last

        #expect(actual == expectedDetail)
    }

    // Five migraines logged with too little of the history before them: the rule still decides, and
    // says why.
    @Test func withFiveMigrainesTheRuleSaysItWaitsForTheHistoryBeforeThem() {
        let risk = MigraineRisk(level: .low, basis: .pressureDropRule, migrainesLogged: 5)
        let expectedDetail = "A general rule decides until your history holds 24 hours of pressure from before your migraines: "
            + "a drop of 6 hPa or more in a day means high risk."

        let actual = MigraineRiskLabel(risk, in: .hectopascals, locale: Locale(identifier: "en_US")).details.last

        #expect(actual == expectedDetail)
    }

    @Test func aRiskTheModelDecidesSaysItWasLearnedFromTheMigrainesLogged() {
        let risk = MigraineRisk(level: .moderate, basis: .logisticRegression(probability: 0.6), migrainesLogged: 7)
        let expectedSymbol: String? = "exclamationmark.circle"
        let expectedTitle = "Moderate migraine risk"
        let expectedDetails = ["For the next 24 hours.", "Learned from the 7 migraines you've logged."]
        let expectedAccessibilityLabel = "Moderate migraine risk for the next 24 hours. Learned from the 7 migraines you've logged."

        let actual = MigraineRiskLabel(risk, in: .hectopascals, locale: Locale(identifier: "en_US"))

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    @Test func aLowRiskShowsACheck() {
        let risk = MigraineRisk(level: .low, basis: .logisticRegression(probability: 0.1), migrainesLogged: 5)
        let expectedSymbol: String? = "checkmark.circle"
        let expectedTitle = "Low migraine risk"

        let actual = MigraineRiskLabel(risk, in: .hectopascals, locale: Locale(identifier: "en_US"))

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
    }

    @Test func noRecentWeatherSaysWhatTheRiskWaitsFor() {
        let expectedSymbol: String? = nil
        let expectedDetails = ["It shows once weather data for the last 3 hours is in."]

        let actual = MigraineRiskLabel.noRecentWeather

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.details == expectedDetails)
    }

    @Test func anUnavailableRiskSaysItTriesAgain() {
        let expectedSymbol: String? = nil
        let expectedDetails = ["The risk couldn't be worked out. It tries again when new weather data comes in."]

        let actual = MigraineRiskLabel.unavailable

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.details == expectedDetails)
    }
}
