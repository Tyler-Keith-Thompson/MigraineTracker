import Foundation
import MigraineLog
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

        let actual = MigraineRiskLabel(missing, of: .migraine)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    @Test func oneMoreMigraineIsSaidInTheSingular() {
        let missing = InsufficientData.migraines(remaining: 1)
        let expected = "Log 1 more migraine and Headfront will start estimating your risk."

        let actual = MigraineRiskLabel(missing, of: .migraine).title

        #expect(actual == expected)
    }

    @Test func withNoMigrainesLoggedTheLabelAsksForFive() {
        let missing = InsufficientData.migraines(remaining: 5)
        let expected = "Log 5 more migraines and Headfront will start estimating your risk."

        let actual = MigraineRiskLabel(missing, of: .migraine).title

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

        let actual = MigraineRiskLabel(missing, of: .migraine)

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

        let actual = (1 ... 5).map { MigraineRiskLabel(InsufficientData.migraines(remaining: $0), of: .migraine).title }

        #expect(actual == expected)
        #expect(!actual.contains { $0.localizedCaseInsensitiveContains("rule") })
    }

    @Test func aRiskTheModelDecidesSaysItWasLearnedFromTheMigrainesLogged() {
        let risk = MigraineRisk(probability: 0.6, migrainesLogged: 7)
        let expectedSymbol: String? = "exclamationmark.circle"
        let expectedTitle = "Moderate migraine risk"
        let expectedDetails = ["For the next 24 hours.", "Learned from the 7 migraines you've logged."]
        let expectedAccessibilityLabel = "Moderate migraine risk for the next 24 hours. Learned from the 7 migraines you've logged."

        let actual = MigraineRiskLabel(risk, of: .migraine)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    @Test func aLowRiskShowsACheck() {
        let risk = MigraineRisk(probability: 0.1, migrainesLogged: 5)
        let expectedSymbol: String? = "checkmark.circle"
        let expectedTitle = "Low migraine risk"

        let actual = MigraineRiskLabel(risk, of: .migraine)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
    }

    @Test func noRecentWeatherSaysWhatTheRiskWaitsFor() {
        let expectedSymbol: String? = nil
        let expectedDetails = ["It shows once weather data for the last 3 hours is in."]

        let actual = MigraineRiskLabel.noRecentWeather(of: .migraine)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.details == expectedDetails)
    }

    @Test func anUnavailableRiskSaysItTriesAgain() {
        let expectedSymbol: String? = nil
        let expectedDetails = ["The risk couldn't be worked out. It tries again when new weather data comes in."]

        let actual = MigraineRiskLabel.unavailable(of: .migraine)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.details == expectedDetails)
    }

    @Test func eachLabelNamesTheKindItIsTheRiskOf() throws {
        let sinus = PainKind.other(name: try PainName("Sinus pain"))
        let expected = [
            "High joint pain risk",
            "Log 3 more episodes of back pain and Headfront will start estimating your risk.",
            "Headache risk",
            "Sinus pain risk",
            "Back pain risk"
        ]

        let actual = [
            MigraineRiskLabel(MigraineRisk(probability: 0.9, migrainesLogged: 9), of: .jointPain(nil)).title,
            MigraineRiskLabel(InsufficientData.migraines(remaining: 3), of: .backPain).title,
            MigraineRiskLabel(InsufficientData.migraineHours, of: .headache).title,
            MigraineRiskLabel.noRecentWeather(of: sinus).title,
            MigraineRiskLabel.unavailable(of: .backPain).title
        ]

        #expect(actual == expected)
    }

    @Test func aRiskOfAnotherKindSaysItWasLearnedFromThatKindsEntries() {
        let expected = "Low joint pain risk for the next 24 hours. Learned from the 9 episodes of joint pain you've logged."

        let actual = MigraineRiskLabel(MigraineRisk(probability: 0.1, migrainesLogged: 9), of: .jointPain(nil)).accessibilityLabel

        #expect(actual == expected)
    }

    @Test func theLabelOfAnAssessmentIsTheLabelOfWhatItCameTo() {
        let risk = MigraineRisk(probability: 0.6, migrainesLogged: 6)
        let expected = [
            MigraineRiskLabel(risk, of: .headache),
            MigraineRiskLabel(InsufficientData.migraineHours, of: .headache),
            MigraineRiskLabel.noRecentWeather(of: .headache),
            MigraineRiskLabel.unavailable(of: .headache)
        ]

        let actual = [
            MigraineRiskLabel(RiskAssessment.risk(risk), of: .headache),
            MigraineRiskLabel(RiskAssessment.insufficientData(.migraineHours), of: .headache),
            MigraineRiskLabel(RiskAssessment.noRecentWeather, of: .headache),
            MigraineRiskLabel(RiskAssessment.unavailable, of: .headache)
        ]

        #expect(actual == expected)
    }
}
