import Foundation
import MigrainePrediction
import Testing
@testable import HomeFeature

@Suite
struct MigraineRiskLabelTests {
    @Test func withFewerThanFiveMigrainesTheLabelSaysHowManyMoreToLogInItsTitle() {
        let missing = InsufficientData.migraines(remaining: 3)
        let expectedSymbol: String? = nil
        let expectedTitle = "Log 3 more migraines and Headfront will start estimating your risk."
        let expectedDetails: [String] = []
        let expectedAccessibilityLabel = "Log 3 more migraines and Headfront will start estimating your risk."

        let actual = MigraineRiskLabel(missing)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    @Test func oneMoreMigraineIsSaidInTheSingular() {
        let missing = InsufficientData.migraines(remaining: 1)
        let expected = "Log 1 more migraine and Headfront will start estimating your risk."

        let actual = MigraineRiskLabel(missing).title

        #expect(actual == expected)
    }

    @Test func withNoMigrainesLoggedTheLabelAsksForFive() {
        let missing = InsufficientData.migraines(remaining: 5)
        let expected = "Log 5 more migraines and Headfront will start estimating your risk."

        let actual = MigraineRiskLabel(missing).title

        #expect(actual == expected)
    }

    // Five migraines logged with too little of the history before them: no risk yet, and it says why.
    @Test func withTooFewHoursBeforeTheMigrainesTheLabelSaysWhatItWaitsFor() {
        let missing = InsufficientData.migraineHours
        let expectedSymbol: String? = nil
        let expectedTitle = "Migraine risk"
        let expectedDetails = ["Headfront will start estimating your risk once it has 24 hours of weather from the days before your migraines."]
        let expectedAccessibilityLabel = "Migraine risk. Headfront will start estimating your risk once it has 24 hours of weather "
            + "from the days before your migraines."

        let actual = MigraineRiskLabel(missing)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    // Against a naive reference: every count the screen can be given is said as it is, and no
    // title speaks of a rule.
    @Test func everyCountOfMigrainesStillNeededIsSaidAsItIs() {
        let expected = (1 ... 5).map { count in
            "Log \(count) more \(count == 1 ? "migraine" : "migraines") and Headfront will start estimating your risk."
        }

        let actual = (1 ... 5).map { MigraineRiskLabel(InsufficientData.migraines(remaining: $0)).title }

        #expect(actual == expected)
        #expect(!actual.contains { $0.localizedCaseInsensitiveContains("rule") })
    }

    @Test func aRiskTheModelDecidesSaysItWasLearnedFromTheMigrainesLogged() {
        let risk = MigraineRisk(probability: 0.6, migrainesLogged: 7)
        let expectedSymbol: String? = "exclamationmark.circle"
        let expectedTitle = "Moderate migraine risk"
        let expectedDetails = ["For the next 24 hours.", "Learned from the 7 migraines you've logged."]
        let expectedAccessibilityLabel = "Moderate migraine risk for the next 24 hours. Learned from the 7 migraines you've logged."

        let actual = MigraineRiskLabel(risk)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    @Test func aLowRiskShowsACheck() {
        let risk = MigraineRisk(probability: 0.1, migrainesLogged: 5)
        let expectedSymbol: String? = "checkmark.circle"
        let expectedTitle = "Low migraine risk"

        let actual = MigraineRiskLabel(risk)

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
