import Foundation
import MigraineLog
import MigrainePrediction
import PressureUnits
import Testing
@testable import HomeFeature

@Suite
struct MigraineRiskLabelTests {
    @Test func withMigrainesStillToLogTheLabelSaysHowManyMoreInItsTitle() {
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

    // A model fits from the first migraine, so one to go is the first.
    @Test func beforeTheFirstMigraineTheLabelSaysToLogIt() {
        let missing = InsufficientData.migraines(remaining: 1)
        let expected = "Log your first migraine and Headfront will start estimating your risk."

        let actual = MigraineRiskLabel(missing, of: .migraine).title

        #expect(actual == expected)
    }

    @Test func fiveMoreMigrainesReadInThePlural() {
        let missing = InsufficientData.migraines(remaining: 5)
        let expected = "Log 5 more migraines and Headfront will start estimating your risk."

        let actual = MigraineRiskLabel(missing, of: .migraine).title

        #expect(actual == expected)
    }

    // The first migraine was the first entry, logged under a day ago: no hour has gone a day without
    // one yet, so the wait is for a day of logging, and it says so rather than asking for weather.
    @Test func withLoggingBegunUnderADayAgoTheLabelSaysTheRiskStartsADayAfter() {
        let missing = InsufficientData.loggingTooRecent
        let expectedSymbol: String? = nil
        let expectedTitle = "Migraine risk"
        let expectedSummary = ["Headfront will start estimating your risk a day after you started logging."]
        let expectedAccessibilityLabel = "Migraine risk. Headfront will start estimating your risk a day after you started logging."

        let actual = MigraineRiskLabel(missing, of: .migraine)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.summary == expectedSummary)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    // Five migraines logged with too little of the history before them: no risk yet, and it says why.
    @Test func withTooFewHoursBeforeTheMigrainesTheLabelSaysWhatItWaitsFor() {
        let missing = InsufficientData.migraineHours
        let expectedSymbol: String? = nil
        let expectedTitle = "Migraine risk"
        let expectedSummary = ["Headfront will start estimating your risk once it has 24 hours of weather from the days before your migraines."]
        let expectedAccessibilityLabel = "Migraine risk. Headfront will start estimating your risk once it has 24 hours of weather "
            + "from the days before your migraines."

        let actual = MigraineRiskLabel(missing, of: .migraine)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.summary == expectedSummary)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    // Against a naive reference: every count the screen can be given is said as it is, and no
    // title speaks of a rule.
    @Test func everyCountOfMigrainesStillNeededIsSaidAsItIs() {
        let expected = (1 ... 5).map { count in
            "Log \(count == 1 ? "your first migraine" : "\(count) more migraines") and Headfront will start estimating your risk."
        }

        let actual = (1 ... 5).map { MigraineRiskLabel(InsufficientData.migraines(remaining: $0), of: .migraine).title }

        #expect(actual == expected)
        #expect(!actual.contains { $0.localizedCaseInsensitiveContains("rule") })
    }

    // No episode compared yet, and an interval of a single point: as sure as a risk gets.
    @Test func aRiskTheModelDecidesSaysWhatItComparedAndHowSureItIs() {
        let risk = MigraineRisk(probability: 0.6, median: 0.6, interval: 0.6 ... 0.6, usualProbability: 0.4, migrainesLogged: 7)
        let expectedSymbol: String? = "exclamationmark.circle"
        let expectedTitle = "Moderate migraine risk"
        let expectedDetails = [
            "For the next 24 hours.",
            "Headfront needs a few more days of logging to compare the forecast with your migraine days.",
            "How sure: strong pattern, from 7 migraines."
        ]
        let expectedSummary = ["Not enough logging yet to compare with your migraine days."]
        let expectedAccessibilityLabel = "Moderate migraine risk for the next 24 hours. "
            + "Headfront needs a few more days of logging to compare the forecast with your migraine days. "
            + "How sure: strong pattern, from 7 migraines."

        let actual = MigraineRiskLabel(risk, of: .migraine, unit: .inchesOfMercury, locale: Locale(identifier: "en_US"))

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.summary == expectedSummary)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    @Test func aLowRiskShowsACheck() {
        let risk = MigraineRisk(probability: 0.1, median: 0.1, interval: 0.1 ... 0.1, usualProbability: 0.4, migrainesLogged: 5)
        let expectedSymbol: String? = "checkmark.circle"
        let expectedTitle = "Low migraine risk"

        let actual = MigraineRiskLabel(risk, of: .migraine, unit: .inchesOfMercury, locale: Locale(identifier: "en_US"))

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
    }

    @Test func noRecentWeatherSaysWhatTheRiskWaitsFor() {
        let expectedSymbol: String? = nil
        let expectedSummary = ["It shows once weather data for the last 3 hours is in."]

        let actual = MigraineRiskLabel.noRecentWeather(of: .migraine)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.summary == expectedSummary)
    }

    @Test func anUnavailableRiskSaysItTriesAgain() {
        let expectedSymbol: String? = nil
        let expectedSummary = ["The risk couldn't be worked out. It tries again when new weather data comes in."]

        let actual = MigraineRiskLabel.unavailable(of: .migraine)

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.summary == expectedSummary)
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
            MigraineRiskLabel(
                MigraineRisk(probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 9),
                of: .jointPain(nil),
                unit: .hectopascals,
                locale: Locale(identifier: "en_US")
            ).title,
            MigraineRiskLabel(InsufficientData.migraines(remaining: 3), of: .backPain).title,
            MigraineRiskLabel(InsufficientData.migraineHours, of: .headache).title,
            MigraineRiskLabel.noRecentWeather(of: sinus).title,
            MigraineRiskLabel.unavailable(of: .backPain).title
        ]

        #expect(actual == expected)
    }

    @Test func aRiskOfAnotherKindSpeaksOfThatKindsDaysAndEntries() {
        let expected = "Low joint pain risk for the next 24 hours. "
            + "Headfront needs a few more days of logging to compare the forecast with your joint pain days. "
            + "How sure: strong pattern, from 9 episodes of joint pain."

        let actual = MigraineRiskLabel(
            MigraineRisk(probability: 0.1, median: 0.1, interval: 0.1 ... 0.1, usualProbability: 0.4, migrainesLogged: 9),
            of: .jointPain(nil),
            unit: .hectopascals,
            locale: Locale(identifier: "en_US")
        ).accessibilityLabel

        #expect(actual == expected)
    }

    @Test func theLabelOfAnAssessmentIsTheLabelOfWhatItCameTo() {
        let risk = MigraineRisk(probability: 0.6, median: 0.6, interval: 0.6 ... 0.6, usualProbability: 0.4, migrainesLogged: 6)
        let locale = Locale(identifier: "en_US")
        let expected = [
            MigraineRiskLabel(risk, of: .headache, unit: .hectopascals, locale: locale),
            MigraineRiskLabel(InsufficientData.migraineHours, of: .headache),
            MigraineRiskLabel.noRecentWeather(of: .headache),
            MigraineRiskLabel.unavailable(of: .headache)
        ]

        let actual = [
            MigraineRiskLabel(RiskAssessment.risk(risk), of: .headache, unit: .hectopascals, locale: locale),
            MigraineRiskLabel(RiskAssessment.insufficientData(.migraineHours), of: .headache, unit: .hectopascals, locale: locale),
            MigraineRiskLabel(RiskAssessment.noRecentWeather, of: .headache, unit: .hectopascals, locale: locale),
            MigraineRiskLabel(RiskAssessment.unavailable, of: .headache, unit: .hectopascals, locale: locale)
        ]

        #expect(actual == expected)
    }

    // Each certainty in the insights' words, with the count the risk was learned from; too early to
    // tell says how few that is, in the singular for one.
    @Test(arguments: [
        (RiskCertainty.tooEarlyToTell, 1, "How sure: too early to tell; 1 migraine is not a pattern."),
        (.tooEarlyToTell, 2, "How sure: too early to tell; 2 migraines are not a pattern yet."),
        (.earlySign, 5, "How sure: early sign, from 5 migraines."),
        (.someEvidence, 12, "How sure: some evidence, from 12 migraines."),
        (.strongPattern, 30, "How sure: strong pattern, from 30 migraines.")
    ])
    func eachCertaintyIsSaidInTheInsightsWords(certainty: RiskCertainty, count: Int, expected: String) {
        let actual = MigraineRiskLabel.certainty(certainty, from: count, of: .migraine)

        #expect(actual == expected)
    }

    // A wide interval, odds from about 0.05 to 1.5, and two migraines: too early to tell.
    @Test func aRiskFromTwoMigrainesSaysItIsTooEarlyToTell() {
        let risk = MigraineRisk(probability: 0.3, median: 0.3, interval: 0.05 ... 0.6, usualProbability: 0.1, migrainesLogged: 2)
        let expected = "How sure: too early to tell; 2 migraines are not a pattern yet."

        let actual = MigraineRiskLabel(risk, of: .migraine, unit: .inchesOfMercury, locale: Locale(identifier: "en_US")).details.last

        #expect(actual == expected)
    }

    @Test func noCertaintyNamesACauseOrAnAura() {
        let sentences = RiskCertainty.allCases.flatMap { certainty in
            [1, 2, 9].map { MigraineRiskLabel.certainty(certainty, from: $0, of: .migraine) }
        }

        let actual = sentences.filter { $0.localizedCaseInsensitiveContains("cause") || $0.localizedCaseInsensitiveContains("aura") }

        #expect(actual.isEmpty)
    }
}
