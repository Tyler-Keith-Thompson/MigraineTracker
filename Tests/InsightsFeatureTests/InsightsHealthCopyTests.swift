import Foundation
import InsightsModule
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsFeature

// The Health lines of an episode's card, hand-worked, in GMT and US English: each figure named by
// what was measured, with its unit shown and spoken, beside the usual where there is one; nothing
// called a stress level, no cause claimed and no advice given.
struct InsightsHealthCopyTests {
    @Test func stressFiguresNameWhatWasMeasuredBesideTheUsual() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let health = EpisodeHealth(
            noted: [.stress],
            figures: [
                HealthFigure(measure: .heartRateVariability, value: 38.4, usual: 52),
                HealthFigure(measure: .restingHeartRate, value: 64, usual: 58),
                HealthFigure(measure: .sleep, value: 5.5, usual: nil)
            ]
        )
        let expectedHeading = "You noted stress. Health recorded before it:"
        let expected = [
            CardLine(
                text: "Heart rate variability 38\u{00A0}ms; your usual 52\u{00A0}ms",
                spoken: "Heart rate variability 38 milliseconds; your usual 52 milliseconds"
            ),
            CardLine(
                text: "Resting heart rate 64\u{00A0}bpm; your usual 58\u{00A0}bpm",
                spoken: "Resting heart rate 64 beats a minute; your usual 58 beats a minute"
            ),
            CardLine(text: "Sleep 5\u{00A0}h 30\u{00A0}min", spoken: "Sleep 5 hours 30 minutes")
        ]

        let actualHeading = InsightsCopy.episodeHealthHeading(health)
        let actual = InsightsCopy.healthLines(health, units: units)

        #expect(actualHeading == expectedHeading)
        #expect(actual == expected)
    }

    @Test func poorSleepFiguresSayTheNightAndItsTimesAgainstTheUsual() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let health = EpisodeHealth(
            noted: [.poorSleep, .stress],
            figures: [
                HealthFigure(measure: .sleep, value: 7, usual: nil),
                HealthFigure(measure: .deepSleep, value: 0.75, usual: 1.0 + 1.0 / 60),
                HealthFigure(measure: .awake, value: 1.0 / 60, usual: nil),
                HealthFigure(measure: .bedtime, value: 1 + 10.0 / 60, usual: nil),
                HealthFigure(measure: .wakeTime, value: -40.0 / 60, usual: nil)
            ]
        )
        let expectedHeading = "You noted poor sleep and stress. Health recorded before it:"
        let expected = [
            CardLine(text: "Sleep 7\u{00A0}h", spoken: "Sleep 7 hours"),
            CardLine(
                text: "Deep sleep 45\u{00A0}min; your usual 1\u{00A0}h 1\u{00A0}min",
                spoken: "Deep sleep 45 minutes; your usual 1 hour 1 minute"
            ),
            CardLine(text: "Awake in the night 1\u{00A0}min", spoken: "Awake in the night 1 minute"),
            CardLine(
                text: "Bedtime 1\u{00A0}h 10\u{00A0}min later than your usual",
                spoken: "Bedtime 1 hour 10 minutes later than your usual"
            ),
            CardLine(text: "Wake time 40\u{00A0}min earlier than your usual", spoken: "Wake time 40 minutes earlier than your usual")
        ]

        let actualHeading = InsightsCopy.episodeHealthHeading(health)
        let actual = InsightsCopy.healthLines(health, units: units)

        #expect(actualHeading == expectedHeading)
        #expect(actual == expected)
    }

    // Under half a minute either way rounds to the usual time, rather than "0 min later".
    @Test func aTimeWithinHalfAMinuteOfTheUsualIsTheUsualTime() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let health = EpisodeHealth(
            noted: [.poorSleep],
            figures: [
                HealthFigure(measure: .bedtime, value: 0.49 / 60, usual: nil),
                HealthFigure(measure: .wakeTime, value: -0.49 / 60, usual: nil)
            ]
        )
        let expected = [
            CardLine(text: "Bedtime at your usual time", spoken: "Bedtime at your usual time"),
            CardLine(text: "Wake time at your usual time", spoken: "Wake time at your usual time")
        ]

        let actual = InsightsCopy.healthLines(health, units: units)

        #expect(actual == expected)
    }

    @Test func oneBeatAndOneMillisecondAreSingular() {
        let units = InsightUnits(
            pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let health = EpisodeHealth(
            noted: [.stress],
            figures: [
                HealthFigure(measure: .heartRateVariability, value: 1, usual: nil),
                HealthFigure(measure: .restingHeartRate, value: 1, usual: nil)
            ]
        )
        let expected = ["Heart rate variability 1 millisecond", "Resting heart rate 1 beat a minute"]

        let actual = InsightsCopy.healthLines(health, units: units).map(\.spoken)

        #expect(actual == expected)
    }

    // Every figure of both triggers, each way of the times: no line or heading calls anything a stress
    // level, says what caused what, or tells the person what to do.
    @Test func noLineCallsAnythingAStressLevelClaimsACauseOrGivesAdvice() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let healths = [1.5, -1.5, 0].map { offset in
            EpisodeHealth(
                noted: [.poorSleep, .stress],
                figures: HealthFigure.Measure.allCases.map { HealthFigure(measure: $0, value: offset == 0 ? 0 : 6 + offset, usual: 7) }
                    + [HealthFigure(measure: .bedtime, value: offset, usual: nil), HealthFigure(measure: .wakeTime, value: offset, usual: nil)]
            )
        }
        let refused = [
            "stress level", "stressed", "stress score", "because", "caus", "led to", "due to", "trigger", "should", "try ", "consider",
            "avoid", "recommend", "doctor", "too low", "too high", "bad", "poor ", "good"
        ]
        let expected: [String] = []

        let words = healths.flatMap { health in
            InsightsCopy.healthLines(health, units: units).flatMap { [$0.text, $0.spoken] }
                + [InsightsCopy.episodeWithHealthOpenHint, InsightsCopy.episodeWithHealthCloseHint]
        }
        let actual = words.filter { line in refused.contains { line.lowercased().contains($0) } }

        #expect(actual == expected)
        #expect(InsightsCopy.episodeHealthHeading(healths[0]) == "You noted poor sleep and stress. Health recorded before it:")
    }
}
