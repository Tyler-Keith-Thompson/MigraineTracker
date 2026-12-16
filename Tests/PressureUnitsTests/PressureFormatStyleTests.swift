import Foundation
import Testing
@testable import PressureUnits

@Suite
struct PressureFormatStyleTests {
    @Test func standardPressureReads29Point92InchesOfMercury() {
        let pressure = Measurement(value: 101.325, unit: UnitPressure.kilopascals)
        let expected = FormattedPressure(digits: "29.92", symbol: "inHg", spoken: "29.92 inches of mercury")

        let actual = pressure.formatted(.pressure(in: .inchesOfMercury).locale(Locale(identifier: "en_US")))

        #expect(actual == expected)
    }

    @Test func standardPressureReads1013Hectopascals() {
        let pressure = Measurement(value: 101.325, unit: UnitPressure.kilopascals)
        let expected = FormattedPressure(digits: "1013", symbol: "hPa", spoken: "1013 hectopascals")

        let actual = pressure.formatted(.pressure(in: .hectopascals).locale(Locale(identifier: "en_US")))

        #expect(actual == expected)
    }

    @Test func inchesOfMercuryKeepTheirTrailingZeros() {
        // 101.6 kPa is 30.0025 inHg.
        let pressure = Measurement(value: 101.6, unit: UnitPressure.kilopascals)
        let expected = "30.00"

        let actual = pressure.formatted(.pressure(in: .inchesOfMercury).locale(Locale(identifier: "en_US"))).digits

        #expect(actual == expected)
    }

    @Test func aPressureOf1000HectopascalsOrMoreHasNoGroupingSeparator() {
        let pressure = Measurement(value: 1_050, unit: UnitPressure.hectopascals)
        let expected = FormattedPressure(digits: "1050", symbol: "hPa", spoken: "1050 hectopascals")

        let actual = pressure.formatted(.pressure(in: .hectopascals).locale(Locale(identifier: "en_US")))

        #expect(actual == expected)
    }

    @Test func thePressureIsRoundedBeforeItIsWritten() {
        let pressure = Measurement(value: 29.925, unit: UnitPressure.inchesOfMercury)
        let expected = "29.93"

        let actual = pressure.formatted(.pressure(in: .inchesOfMercury).locale(Locale(identifier: "en_US"))).digits

        #expect(actual == expected)
    }

    @Test(arguments: [(PressureUnit.inchesOfMercury, "0.00"), (.hectopascals, "0")])
    func aPressureJustBelowZeroReadsAsZeroWithoutASign(unit: PressureUnit, expected: String) {
        let pressure = Measurement(value: -0.000_01, unit: UnitPressure.kilopascals)

        let actual = pressure.formatted(.pressure(in: unit).locale(Locale(identifier: "en_US"))).digits

        #expect(actual == expected)
    }

    @Test func theDigitsAndTheWordsAreWrittenForTheLocaleGiven() {
        let pressure = Measurement(value: 101.325, unit: UnitPressure.kilopascals)
        let expected = FormattedPressure(digits: "29,92", symbol: "inHg", spoken: "29,92 Zoll Quecksilbersäule")

        let actual = pressure.formatted(.pressure(in: .inchesOfMercury).locale(Locale(identifier: "de_DE")))

        #expect(actual == expected)
    }

    @Test func settingTheLocaleKeepsTheUnit() {
        let style = PressureFormatStyle(unit: .hectopascals, locale: Locale(identifier: "en_US"))
        let expected = PressureFormatStyle(unit: .hectopascals, locale: Locale(identifier: "de_DE"))

        let actual = style.locale(Locale(identifier: "de_DE"))

        #expect(actual == expected)
    }

    @Test(arguments: PressureUnit.allCases)
    func thePressureStyleWritesInTheUnitGivenForTheCurrentLocale(unit: PressureUnit) {
        let expected = PressureFormatStyle(unit: unit, locale: .autoupdatingCurrent)

        let actual: PressureFormatStyle = .pressure(in: unit)

        #expect(actual == expected)
    }
}
