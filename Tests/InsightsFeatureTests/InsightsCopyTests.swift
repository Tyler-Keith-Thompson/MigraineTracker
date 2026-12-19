import Foundation
import InsightsModule
import MigraineLog
import PressureUnits
import Testing
@testable import InsightsFeature

// The screen's words: none claims a cause, the note says what the patterns aren't, and every
// threshold is written in the person's units. A pattern's whole sentence is pinned by the view
// tests, over a history worked out to give one; here, every event's phrase, which those can't all
// reach. Each test is self-contained.
@Suite("InsightsFeature: the words")
struct InsightsCopyTests {
    // "Cause", "caused", "trigger", "triggered", "because": words that would say an event set the pain
    // off, which a case-crossover can't show. The note, which says these are patterns, not causes, is
    // the one place "cause" may appear, and isn't checked here.
    @Test(arguments: PressureUnit.allCases, TemperatureUnit.allCases)
    func noEventClaimsACause(pressureUnit: PressureUnit, temperatureUnit: TemperatureUnit) {
        let units = InsightUnits(pressureUnit: pressureUnit, temperatureUnit: temperatureUnit, locale: Locale(identifier: "en_US"))
        let forbidden = ["cause", "trigger", "because"]

        let actual = Exposure.allCases.map { InsightsCopy.event($0, units: units).lowercased() }

        for phrase in actual {
            #expect(!forbidden.contains { phrase.contains($0) }, "\(phrase)")
        }
    }

    @Test func theScreensOtherWordsClaimNoCause() throws {
        let forbidden = ["cause", "trigger", "because"]
        let words = [
            InsightsCopy.title,
            InsightsCopy.loading,
            InsightsCopy.failed,
            InsightsCopy.notedHeading,
            InsightsCopy.needsMore(3, of: .migraine),
            InsightsCopy.checked(19, standingOut: 2, kind: .migraine),
            InsightsCopy.checked(0, standingOut: 0, kind: .migraine),
            InsightsCopy.certainty(.earlySign),
            InsightsCopy.certainty(.someEvidence),
            InsightsCopy.certainty(.strongPattern),
            InsightsCopy.noted(TriggerCount(trigger: .listed(.stress), episodes: 2), of: 5, kind: .migraine),
            InsightsCopy.noted(TriggerCount(trigger: .named(try TriggerName("Hunger")), episodes: 1), of: 1, kind: .headache)
        ].map { $0.lowercased() }

        for phrase in words {
            #expect(!forbidden.contains { phrase.contains($0) }, "\(phrase)")
        }
    }

    @Test func theNoteSaysTheseArePatternsAndNotMedicalAdvice() {
        let expected = "These are patterns, not causes. With few episodes, some can be chance. "
            + "This isn't medical advice: share it with your doctor."

        let actual = InsightsCopy.note

        #expect(actual == expected)
    }

    @Test func checkedThingsAreCountedInWords() {
        let expected = [
            "Checked 19 things; 2 stood out.",
            "Checked 19 things; none stood out yet.",
            "Checked 1 thing; 1 stood out.",
            "Nothing to compare yet: Headfront has no weather from around your episodes of back pain."
        ]

        let actual = [
            InsightsCopy.checked(19, standingOut: 2, kind: .migraine),
            InsightsCopy.checked(19, standingOut: 0, kind: .migraine),
            InsightsCopy.checked(1, standingOut: 1, kind: .migraine),
            InsightsCopy.checked(0, standingOut: 0, kind: .backPain)
        ]

        #expect(actual == expected)
    }

    @Test func aTriggerNotedIsCountedAgainstTheEpisodes() throws {
        let expected = [
            "Before 6 of your 10 migraines, you noted poor sleep.",
            "Before 2 of your 3 episodes of joint pain, you noted Hunger.",
            "Before your headache, you noted stress."
        ]

        let actual = [
            InsightsCopy.noted(TriggerCount(trigger: .listed(.poorSleep), episodes: 6), of: 10, kind: .migraine),
            InsightsCopy.noted(TriggerCount(trigger: .named(try TriggerName("Hunger")), episodes: 2), of: 3, kind: .jointPain(nil)),
            InsightsCopy.noted(TriggerCount(trigger: .listed(.stress), episodes: 1), of: 1, kind: .headache)
        ]

        #expect(actual == expected)
    }

    // Customary units with Fahrenheit, as the United States measures; metric with Celsius. A
    // temperature's change converts as a change: 5 °C of it is 9 °F, not 41.
    @Test func thresholdsAreWrittenInThePersonsUnits() {
        let customary = InsightUnits(pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"))
        let metric = InsightUnits(pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"))
        let expected = ["0.18 inHg", "0.09 inHg", "9 °F", "12 mph", "0.4 in", "1,640 ft", "6 hPa", "3 hPa", "5 °C", "20 km/h", "10 mm", "500 m"]

        let actual = [
            customary.pressure(6), customary.pressure(3), customary.temperatureChange(5),
            customary.speed(20), customary.rain(10), customary.height(500),
            metric.pressure(6), metric.pressure(3), metric.temperatureChange(5), metric.speed(20), metric.rain(10), metric.height(500)
        ]

        #expect(actual == expected)
    }

    @Test func everyEventIsWrittenWithItsThreshold() {
        let units = InsightUnits(pressureUnit: .hectopascals, temperatureUnit: .celsius, locale: Locale(identifier: "en_US"))
        let expected = [
            "after the pressure fell 6 hPa or more over a day",
            "after the pressure rose 6 hPa or more over a day",
            "after the pressure fell 3 hPa or more in 3 hours",
            "after your phone's barometer fell 3 hPa or more in 3 hours",
            "after your phone's barometer rose 3 hPa or more in 3 hours",
            "after the temperature rose 5 °C or more over a day",
            "after the temperature fell 5 °C or more over a day",
            "after the humidity rose 20 points or more over a day",
            "after the wind's gusts picked up by 20 km/h or more over 12 hours",
            "after 10 mm or more of rain or snow over a day",
            "when the air quality index was 101 or more",
            "when fine particles (PM2.5) were at 35.5 µg/m³ or more",
            "when ozone was at 140 µg/m³ or more",
            "when pollen was at 50 grains per cubic meter or more",
            "after travel moved your time zone by 2 hours or more over 3 days",
            "after you went up or down 500 m or more in a day",
            "on days with 6 hours or more booked in your calendar",
            "the day before 6 hours or more booked in your calendar",
            "on public holidays"
        ]

        let actual = Exposure.allCases.map { InsightsCopy.event($0, units: units) }

        #expect(actual == expected)
    }
}
