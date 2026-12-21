import Foundation
import MigraineLog
import MigrainePrediction
import Testing
@testable import HomeFeature

@Suite
struct KindRiskLabelTests {
    @Test func aRiskIsItsLevelAndKindBesideItsSymbol() {
        let assessment = RiskAssessment.risk(MigraineRisk(
            probability: 0.8, median: 0.8, interval: 0.8 ... 0.8, usualProbability: 0.4, migrainesLogged: 7
        ))
        let expectedSymbol: String? = "exclamationmark.triangle.fill"
        let expectedText = "High headache risk"
        let expectedAccessibilityLabel = "High headache risk for the next 24 hours."

        let actual = KindRiskLabel(assessment, of: .headache)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.text == expectedText)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    @Test(arguments: [
        (PainKind.migraine, 1, "Log your first migraine to see your migraine risk."),
        (.headache, 4, "Log 4 more headaches to see your headache risk."),
        (.jointPain(nil), 5, "Log 5 more episodes of joint pain to see your joint pain risk."),
        (.backPain, 1, "Log your first episode of back pain to see your back pain risk."),
        (.backPain, 2, "Log 2 more episodes of back pain to see your back pain risk.")
    ])
    // One to go is the first, as a model fits from the first entry on.
    func tooFewEntriesSaysToLogTheFirstOrHowManyMoreOfTheKind(kind: PainKind, remaining: Int, expected: String) {
        let actual = KindRiskLabel(.insufficientData(.migraines(remaining: remaining)), of: kind)

        #expect(actual.text == expected)
        #expect(actual.accessibilityLabel == expected)
        #expect(actual.symbolName == nil)
    }

    @Test func tooFewHoursBeforeTheEntriesSaysWhatTheRiskWaitsFor() {
        let expected = "Your back pain risk shows once Headfront has 24 hours of weather from the days before your episodes of back pain."

        let actual = KindRiskLabel(.insufficientData(.migraineHours), of: .backPain)

        #expect(actual.text == expected)
        #expect(actual.symbolName == nil)
    }

    // The first entry was logged under a day ago: the wait is for a day of logging.
    @Test func loggingBegunUnderADayAgoSaysTheRiskShowsADayAfter() {
        let expected = "Your headache risk shows a day after you started logging."

        let actual = KindRiskLabel(.insufficientData(.loggingTooRecent), of: .headache)

        #expect(actual.text == expected)
        #expect(actual.accessibilityLabel == expected)
        #expect(actual.symbolName == nil)
    }

    @Test func noRecentWeatherSaysWhatTheRiskWaitsFor() {
        let expected = "Your migraine risk shows once weather data for the last 3 hours is in."

        let actual = KindRiskLabel(.noRecentWeather, of: .migraine)

        #expect(actual.text == expected)
    }

    @Test func anUnavailableRiskSaysItCouldNotBeWorkedOut() throws {
        let expected = "Your Sinus pain risk couldn't be worked out."

        let actual = KindRiskLabel(.unavailable, of: .other(name: try PainName("Sinus pain")))

        #expect(actual.text == expected)
    }
}
