import Foundation
import Hunches
import MigraineLog
import PressureUnits
import Testing
import TrainingSetModule
@testable import InsightsFeature

// A hunch as typed, in the person's units, and the hunch it makes, in the hunch's own.
struct HunchDraftTests {
    // The owner's, typed in inches of mercury and Fahrenheit: kept in hectopascals and Celsius.
    @Test func theOwnersHunchTypedInInchesAndFahrenheitIsKeptInHectopascalsAndCelsius() throws {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        var draft = HunchDraft(kinds: .only(PainKind.migraine.category), units: units)
        draft.conditions = [
            HunchDraft.Condition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: "29.6"),
            HunchDraft.Condition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: "20"),
            HunchDraft.Condition(series: .relativeHumidity, measure: .twentyFourHourChange, direction: .atOrAbove, threshold: "20")
        ]
        let expectedPressure = Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
        let expectedTemperature = 20.0 * 5 / 9

        let actual = try draft.hunch(units: units)

        #expect(actual.kinds == .only(PainKind.migraine.category))
        #expect(actual.conditions.map(\.series) == [.weatherPressure, .temperature, .relativeHumidity])
        #expect(abs(actual.conditions[0].threshold - expectedPressure) < 1e-9)
        #expect(abs(actual.conditions[1].threshold - expectedTemperature) < 1e-9)
        #expect(actual.conditions[2].threshold == 20)
    }

    // A temperature level converts with its offset: 41 °F is 5 °C.
    @Test func aTemperatureLevelInFahrenheitConvertsWithItsOffset() throws {
        let units = InsightUnits(
            pressureUnit: .hectopascals,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        var draft = HunchDraft(kinds: .all, units: units)
        draft.conditions = [HunchDraft.Condition(series: .temperature, measure: .level, direction: .atOrBelow, threshold: "41")]
        let expected = 5.0

        let actual = try draft.hunch(units: units).conditions[0].threshold

        #expect(abs(actual - expected) < 1e-9)
    }

    @Test(arguments: ["", "  ", "abc", "29.6.1"])
    func aThresholdThatIsntANumberSaysWhichCondition(typed: String) {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        var draft = HunchDraft(kinds: .all, units: units)
        draft.conditions.append(HunchDraft.Condition(series: .relativeHumidity, measure: .level, direction: .atOrAbove, threshold: typed))

        #expect(throws: HunchProblem.notANumber(condition: 2)) {
            try draft.hunch(units: units)
        }
    }

    @Test func aChangeBelowZeroSaysWhichCondition() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        var draft = HunchDraft(kinds: .all, units: units)
        draft.conditions = [HunchDraft.Condition(series: .weatherPressure, measure: .threeHourChange, direction: .atOrBelow, threshold: "-0.1")]

        #expect(throws: HunchProblem.negativeChange(condition: 1)) {
            try draft.hunch(units: units)
        }
    }

    @Test func noConditionsThrowsNoConditions() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        var draft = HunchDraft(kinds: .all, units: units)
        draft.conditions = []

        #expect(throws: HunchProblem.noConditions) {
            try draft.hunch(units: units)
        }
    }

    @Test func fourConditionsThrowTooManyConditions() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        var draft = HunchDraft(kinds: .all, units: units)
        draft.conditions = Array(repeating: draft.conditions[0], count: 4)

        #expect(!draft.canAddCondition)
        #expect(throws: HunchProblem.tooManyConditions) {
            try draft.hunch(units: units)
        }
    }

    // Kept, then opened to change: each threshold reads as typed, in the person's units.
    @Test func aHunchKeptOpensWithItsThresholdsAsTyped() throws {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        let hunch = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
            HunchCondition(
                series: .weatherPressure,
                measure: .level,
                direction: .atOrBelow,
                threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
            ),
            HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 20.0 * 5 / 9)
        ])
        let expected = ["29.6", "20"]

        let actual = HunchDraft(editing: hunch, units: units)

        #expect(actual.id == hunch.id)
        #expect(actual.kinds == hunch.kinds)
        #expect(actual.conditions.map(\.threshold) == expected)
        #expect(try actual.hunch(units: units).id == hunch.id)
    }

    // A step of 0.05 inHg from the grid: 29.62 sits on 29.6, so a step up lands on 29.65 and one down
    // on 29.55; a change never steps below 0.
    @Test func steppingMovesOnTheStepsGridAndAChangeStopsAtZero() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        let level = HunchDraft.Condition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: "29.62")
        let change = HunchDraft.Condition(series: .temperature, measure: .sixHourChange, direction: .atOrBelow, threshold: "0")

        let actualUp = level.stepped(1, units: units).threshold
        let actualDown = level.stepped(-1, units: units).threshold
        let actualChange = change.stepped(-1, units: units).threshold

        #expect(actualUp == "29.65")
        #expect(actualDown == "29.55")
        #expect(actualChange == "0")
    }

    // A new series or measure starts its threshold again: a pressure's number means nothing as a
    // humidity, nor a level as a change. The direction stays.
    @Test func pickingAnotherSeriesOrMeasureStartsTheThresholdAgain() {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        let condition = HunchDraft.Condition(series: .weatherPressure, measure: .level, direction: .atOrAbove, threshold: "29.6")
        let expectedHumidity = HunchDraft.Condition(series: .relativeHumidity, measure: .level, direction: .atOrAbove, threshold: "80")
        let expectedChange = HunchDraft.Condition(series: .weatherPressure, measure: .threeHourChange, direction: .atOrAbove, threshold: "0.1")

        let actualHumidity = condition.picking(.relativeHumidity, units: units)
        let actualChange = condition.picking(HunchCondition.Measure.threeHourChange, units: units)

        #expect(actualHumidity == expectedHumidity)
        #expect(actualChange == expectedChange)
    }

    // The locale's decimal separator and its own digits: "29,6" in German, "٢٩٫٦" in Arabic.
    @Test(arguments: [("de_DE", "29,6"), ("ar_EG", "٢٩٫٦"), ("en_US", " 29.6 ")])
    func aThresholdIsReadInTheLocalesDigits(identifier: String, typed: String) {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: identifier),
            calendar: TrainingSet.gregorianInGMT
        )
        let expected = 29.6

        let actual = units.typedNumber(typed)

        #expect(actual == expected)
    }

    // In German "1.013" is a thousand and thirteen written with a grouping separator, not 1.013: it
    // isn't read as a number, and keeping it says to write the number with a comma for decimals and
    // no grouping. In English the grouping separator is the comma.
    @Test(arguments: [("de_DE", "1.013", ","), ("de_DE", "29.6", ","), ("en_US", "1,013", ".")])
    func aNumberWithAGroupingSeparatorOrAnotherDecimalPointSaysHowToWriteIt(identifier: String, typed: String, separator: String) {
        let units = InsightUnits(
            pressureUnit: .hectopascals,
            temperatureUnit: .celsius,
            locale: Locale(identifier: identifier),
            calendar: TrainingSet.gregorianInGMT
        )
        var draft = HunchDraft(kinds: .all, units: units)
        draft.conditions = [HunchDraft.Condition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: typed)]

        let actual = units.typedNumber(typed)

        #expect(actual == nil)
        #expect(throws: HunchProblem.separator(condition: 1, decimalSeparator: separator)) {
            try draft.hunch(units: units)
        }
    }

    // 1002.4 hPa, typed in hectopascals, opens in inches of mercury as "29.6", about 1002.37 hPa:
    // kept unchanged, it stays 1002.4 rather than moving to the rounded digits' value; changed, it
    // takes the digits typed.
    @Test func aThresholdKeptUnchangedKeepsItsValueRatherThanItsRoundedDigits() throws {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury,
            temperatureUnit: .fahrenheit,
            locale: Locale(identifier: "en_US"),
            calendar: TrainingSet.gregorianInGMT
        )
        let hunch = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4)])
        let expectedUnchanged = 1_002.4
        let expectedChanged = Measurement(value: 29.65, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
        let opened = HunchDraft(editing: hunch, units: units)
        var changed = opened
        changed.conditions[0].threshold = "29.65"
        var flipped = opened
        flipped.conditions[0].direction = .atOrAbove

        let actualUnchanged = try opened.hunch(units: units).conditions[0].threshold
        let actualFlipped = try flipped.hunch(units: units).conditions[0].threshold
        let actualChanged = try changed.hunch(units: units).conditions[0].threshold

        #expect(opened.conditions[0].threshold == "29.6")
        #expect(actualUnchanged == expectedUnchanged)
        #expect(actualFlipped == expectedUnchanged)
        #expect(abs(actualChanged - expectedChanged) < 1e-9)
    }
}
