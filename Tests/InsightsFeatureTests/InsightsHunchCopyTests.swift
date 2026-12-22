import Foundation
import Hunches
import InsightsModule
import MigraineLog
import PressureUnits
import Testing
import TrainingSetModule
@testable import InsightsFeature

// The words of a hunch's card, hand-worked from the owner's hunch: the weather's pressure at 29.6
// inHg or lower, the temperature down 20 °F over 24 hours and the humidity up 20 points over 24, in
// GMT and US English.
struct InsightsHunchCopyTests {
    @Test func theOwnersHunchReadsInInchesAndFahrenheit() throws {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        let hunch = try Hunch(conditions: [
            HunchCondition(
                series: .weatherPressure,
                measure: .level,
                direction: .atOrBelow,
                threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
            ),
            HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 20.0 * 5 / 9),
            HunchCondition(series: .relativeHumidity, measure: .twentyFourHourChange, direction: .atOrAbove, threshold: 20)
        ])
        let expected = CardLine(
            text: "Pressure 29.6\u{00A0}inHg or lower · temperature down 20\u{00A0}°F over 24\u{00A0}h · "
                + "humidity up 20\u{00A0}pts over 24\u{00A0}h",
            spoken: "Pressure 29.6 inches of mercury or lower, temperature down 20 degrees Fahrenheit over 24 hours, "
                + "humidity up 20 points over 24 hours"
        )

        let actual = InsightsCopy.conditions(of: hunch, units: units)

        #expect(actual == expected)
    }

    // 29.6 inHg is 1002.37 hPa, shown to a tenth; a change of 20 °F is one of 11.1 °C.
    @Test func theOwnersHunchReadsInHectopascalsAndCelsius() throws {
        let units = InsightUnits(
            pressureUnit: .hectopascals,
            temperatureUnit: .celsius,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        let hunch = try Hunch(conditions: [
            HunchCondition(
                series: .weatherPressure,
                measure: .level,
                direction: .atOrBelow,
                threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
            ),
            HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 20.0 * 5 / 9),
            HunchCondition(series: .relativeHumidity, measure: .twentyFourHourChange, direction: .atOrAbove, threshold: 20)
        ])
        let expected = "Pressure 1002.4\u{00A0}hPa or lower · temperature down 11.1\u{00A0}°C over 24\u{00A0}h · "
            + "humidity up 20\u{00A0}pts over 24\u{00A0}h"

        let actual = InsightsCopy.conditions(of: hunch, units: units).text

        #expect(actual == expected)
    }

    // A level converts with its offset (0 °C is 32 °F), a humidity level is a percentage, the index
    // has no unit, and the phone's barometer is named apart from the weather's pressure.
    @Test func levelsReadWithTheirOwnUnits() throws {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        let hunch = try Hunch(conditions: [
            HunchCondition(series: .temperature, measure: .level, direction: .atOrBelow, threshold: 0),
            HunchCondition(series: .relativeHumidity, measure: .level, direction: .atOrAbove, threshold: 85),
            HunchCondition(series: .usAirQualityIndex, measure: .threeHourChange, direction: .atOrAbove, threshold: 50)
        ])
        let barometer = try Hunch(conditions: [
            HunchCondition(
                series: .barometer,
                measure: .level,
                direction: .atOrBelow,
                threshold: Measurement(value: 24.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
            )
        ])
        let expected = "Temperature 32\u{00A0}°F or lower · humidity 85% or higher · air quality index up 50 over 3\u{00A0}h"
        let expectedBarometer = "Barometer 24.6\u{00A0}inHg or lower"

        let actual = InsightsCopy.conditions(of: hunch, units: units).text
        let actualBarometer = InsightsCopy.conditions(of: barometer, units: units).text

        #expect(actual == expected)
        #expect(actualBarometer == expectedBarometer)
    }

    @Test func theCountsSayBeforeHowManyEpisodesAndOrdinaryDaysItHeld() {
        let expected = "Held before 1 of your 2 migraines; on 0 of 30 ordinary days."

        let actual = InsightsCopy.held(
            1,
            of: 2,
            ordinaryDays: BaseRate(ordinaryDays: 30, exposedOrdinaryDays: 0),
            kinds: .only(PainKind.migraine.category)
        )

        #expect(actual == expected)
    }

    @Test func withFewerThanAWeekOfOrdinaryDaysOnlyTheEpisodesAreCounted() {
        let expected = "Held before 3 of your 5 entries."

        let actual = InsightsCopy.held(3, of: 5, ordinaryDays: nil, kinds: .all)

        #expect(actual == expected)
    }

    @Test(arguments: [(1, "Held before your 1 headache."), (0, "Didn't hold before your 1 headache.")])
    func oneEpisodeIsNamedAlone(held: Int, expected: String) {
        let actual = InsightsCopy.held(held, of: 1, ordinaryDays: nil, kinds: .only(PainKind.headache.category))

        #expect(actual == expected)
    }

    @Test func noEpisodesSayThereIsNothingToCheckYet() {
        let expected = "No migraines with these readings to check it against yet."

        let actual = InsightsCopy.held(0, of: 0, ordinaryDays: nil, kinds: .only(PainKind.migraine.category))

        #expect(actual == expected)
    }

    // 2026-12-19 21:00 UTC and 2026-12-23 04:00 UTC, in GMT.
    @Test func theLastHourHeldAndTheForecastsNextAreADayAndAnHour() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        let lastHeld = Date(timeIntervalSince1970: 1_797_714_000)
        let next = Date(timeIntervalSince1970: 1_797_998_400)

        let actualLast = InsightsCopy.lastHeld(lastHeld, units: units)
        let actualNever = InsightsCopy.lastHeld(nil, units: units)
        let actualNext = InsightsCopy.forecast(next, forecastRead: true, units: units)
        let actualNotInIt = InsightsCopy.forecast(nil, forecastRead: true, units: units)
        let actualUnread = InsightsCopy.forecast(next, forecastRead: false, units: units)

        #expect(actualLast == "Last held Dec 19, 9\u{202F}PM")
        #expect(actualNever == "Hasn't held yet")
        #expect(actualNext == "Forecast: holds Dec 23, 4\u{202F}AM")
        #expect(actualNotInIt == "Not in the forecast")
        #expect(actualUnread == "Forecast: not available")
    }

    @Test(arguments: [
        (Certainty.tooEarlyToTell, "How sure: too early to tell"),
        (.earlySign, "How sure: early sign"),
        (.someEvidence, "How sure: some evidence"),
        (.strongPattern, "How sure: strong pattern")
    ])
    func howSureIsOneShortLine(certainty: Certainty, expected: String) {
        let actual = InsightsCopy.hunchCertainty(certainty)

        #expect(actual == expected)
    }

    @Test(arguments: [(",", "Condition 2 needs a number with no thousands separator and “,” before any decimals, as in 1013 or 29,6."),
                      (".", "Condition 2 needs a number with no thousands separator and “.” before any decimals, as in 1013 or 29.6.")])
    func aNumberWrittenAsAnotherLocaleWritesItSaysHowToWriteIt(separator: String, expected: String) {
        let actual = InsightsCopy.problem(.separator(condition: 2, decimalSeparator: separator))

        #expect(actual == expected)
    }
}
