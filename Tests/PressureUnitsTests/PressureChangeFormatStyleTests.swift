import Foundation
import Testing
@testable import PressureUnits

@Suite
struct PressureChangeFormatStyleTests {
    @Test func aFallInHectopascalsIsWrittenToTheTenthWithAMinusSign() {
        let change = Measurement(value: -2.44, unit: UnitPressure.hectopascals)
        let expected = FormattedPressure(digits: "-2.4", symbol: "hPa", spoken: "-2.4 hectopascals")

        let actual = change.formatted(.pressureChange(in: .hectopascals).locale(Locale(identifier: "en_US")))

        #expect(actual == expected)
    }

    @Test func aFallInInchesOfMercuryIsWrittenToTheHundredthWithAMinusSign() {
        // 2.44 hPa is 0.072 inHg.
        let change = Measurement(value: -2.44, unit: UnitPressure.hectopascals)
        let expected = FormattedPressure(digits: "-0.07", symbol: "inHg", spoken: "-0.07 inches of mercury")

        let actual = change.formatted(.pressureChange(in: .inchesOfMercury).locale(Locale(identifier: "en_US")))

        #expect(actual == expected)
    }

    @Test func aRiseIsWrittenWithAPlusSign() {
        let change = Measurement(value: 1.5, unit: UnitPressure.hectopascals)
        let expected = FormattedPressure(digits: "+1.5", symbol: "hPa", spoken: "+1.5 hectopascals")

        let actual = change.formatted(.pressureChange(in: .hectopascals).locale(Locale(identifier: "en_US")))

        #expect(actual == expected)
    }

    @Test(arguments: [(PressureUnit.inchesOfMercury, "0.00"), (.hectopascals, "0.0")])
    func aChangeThatRoundsToZeroHasNoSign(unit: PressureUnit, expected: String) {
        let change = Measurement(value: -0.04, unit: UnitPressure.hectopascals)

        let actual = change.formatted(.pressureChange(in: unit).locale(Locale(identifier: "en_US"))).digits

        #expect(actual == expected)
    }

    @Test func aChangeIsRoundedHalfAwayFromZero() {
        let change = Measurement(value: -1.25, unit: UnitPressure.hectopascals)
        let expected = "-1.3"

        let actual = change.formatted(.pressureChange(in: .hectopascals).locale(Locale(identifier: "en_US"))).digits

        #expect(actual == expected)
    }

    @Test func aChangeInAnotherUnitIsConverted() {
        let change = Measurement(value: -0.24, unit: UnitPressure.kilopascals)
        let expected = FormattedPressure(digits: "-2.4", symbol: "hPa", spoken: "-2.4 hectopascals")

        let actual = change.formatted(.pressureChange(in: .hectopascals).locale(Locale(identifier: "en_US")))

        #expect(actual == expected)
    }

    @Test func aChangeOfAThousandHectopascalsOrMoreHasNoGroupingSeparator() {
        let change = Measurement(value: -1_200, unit: UnitPressure.hectopascals)
        let expected = "-1200.0"

        let actual = change.formatted(.pressureChange(in: .hectopascals).locale(Locale(identifier: "en_US"))).digits

        #expect(actual == expected)
    }

    @Test func theDigitsAndTheWordsAreWrittenForTheLocaleGiven() {
        let change = Measurement(value: -2.44, unit: UnitPressure.hectopascals)
        let expected = FormattedPressure(digits: "-2,4", symbol: "hPa", spoken: "-2,4 Hektopascal")

        let actual = change.formatted(.pressureChange(in: .hectopascals).locale(Locale(identifier: "de_DE")))

        #expect(actual == expected)
    }

    @Test func theStyleWritesInTheUnitItWasMadeFor() {
        let expected = PressureUnit.inchesOfMercury

        let actual = PressureChangeFormatStyle.pressureChange(in: .inchesOfMercury).unit

        #expect(actual == expected)
    }
}
