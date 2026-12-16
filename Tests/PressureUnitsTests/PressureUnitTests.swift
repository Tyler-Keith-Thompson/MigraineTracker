import Foundation
import Testing
@testable import PressureUnits

@Suite
struct PressureUnitTests {
    @Test func standardPressureInKilopascalsIs29Point92InchesOfMercury() {
        let pressure = Measurement(value: 101.325, unit: UnitPressure.kilopascals)
        let expected = Measurement(value: 29.92, unit: UnitPressure.inchesOfMercury)

        let actual = PressureUnit.inchesOfMercury.rounded(pressure)

        #expect(actual == expected)
    }

    @Test func standardPressureInKilopascalsIs1013Hectopascals() {
        let pressure = Measurement(value: 101.325, unit: UnitPressure.kilopascals)
        let expected = Measurement(value: 1_013, unit: UnitPressure.hectopascals)

        let actual = PressureUnit.hectopascals.rounded(pressure)

        #expect(actual == expected)
    }

    @Test func standardPressureInHectopascalsIs29Point92InchesOfMercury() {
        let pressure = Measurement(value: 1_013.25, unit: UnitPressure.hectopascals)
        let expected = Measurement(value: 29.92, unit: UnitPressure.inchesOfMercury)

        let actual = PressureUnit.inchesOfMercury.rounded(pressure)

        #expect(actual == expected)
    }

    @Test func aRoundedPressureIsInTheUnitsOwnDimension() {
        let pressure = Measurement(value: 101.325, unit: UnitPressure.kilopascals)
        let expected = [UnitPressure.inchesOfMercury, .hectopascals]

        let actual = PressureUnit.allCases.map { $0.rounded(pressure).unit }

        #expect(actual == expected)
    }

    @Test func inchesOfMercuryHaveTwoDecimalPlacesAndHectopascalsNone() {
        let expected = [2, 0]

        let actual = PressureUnit.allCases.map(\.fractionLength)

        #expect(actual == expected)
    }

    @Test func eachUnitIsKeptUnderTheNameOfItsCase() {
        let expected = ["inchesOfMercury", "hectopascals"]

        let actual = PressureUnit.allCases.map(\.rawValue)

        #expect(actual == expected)
    }

    @Test func halfAHundredthOfAnInchRoundsUp() {
        let pressure = Measurement(value: 29.925, unit: UnitPressure.inchesOfMercury)
        let expected = 29.93

        let actual = PressureUnit.inchesOfMercury.rounded(pressure).value

        #expect(actual == expected)
    }

    @Test func justUnderHalfAHundredthOfAnInchRoundsDown() {
        let pressure = Measurement(value: 29.92499, unit: UnitPressure.inchesOfMercury)
        let expected = 29.92

        let actual = PressureUnit.inchesOfMercury.rounded(pressure).value

        #expect(actual == expected)
    }

    // 1.005 is stored as a double just under it, so scaling by 100 and rounding would give 1.00.
    @Test func aHalfWrittenInDecimalRoundsUpThoughItsDoubleIsJustUnder() {
        let pressure = Measurement(value: 1.005, unit: UnitPressure.inchesOfMercury)
        let expected = 1.01

        let actual = PressureUnit.inchesOfMercury.rounded(pressure).value

        #expect(actual == expected)
    }

    @Test func roundingCarriesIntoTheWholeInches() {
        let pressure = Measurement(value: 29.995, unit: UnitPressure.inchesOfMercury)
        let expected = 30.0

        let actual = PressureUnit.inchesOfMercury.rounded(pressure).value

        #expect(actual == expected)
    }

    @Test func halfAHectopascalRoundsUp() {
        let pressure = Measurement(value: 1_012.5, unit: UnitPressure.hectopascals)
        let expected = 1_013.0

        let actual = PressureUnit.hectopascals.rounded(pressure).value

        #expect(actual == expected)
    }

    @Test func justUnderHalfAHectopascalRoundsDown() {
        let pressure = Measurement(value: 1_012.49, unit: UnitPressure.hectopascals)
        let expected = 1_012.0

        let actual = PressureUnit.hectopascals.rounded(pressure).value

        #expect(actual == expected)
    }

    @Test(arguments: [
        (PressureUnit.inchesOfMercury, -29.925, -29.93),
        (.hectopascals, -1_012.5, -1_013)
    ])
    func aNegativeHalfRoundsAwayFromZero(unit: PressureUnit, value: Double, expected: Double) {
        let pressure = Measurement(value: value, unit: unit.dimension)

        let actual = unit.rounded(pressure).value

        #expect(actual == expected)
    }

    @Test(arguments: PressureUnit.allCases)
    func noPressureIsZero(unit: PressureUnit) {
        let pressure = Measurement(value: 0, unit: UnitPressure.kilopascals)
        let expected = 0.0

        let actual = unit.rounded(pressure).value

        #expect(actual == expected)
    }

    @Test(arguments: PressureUnit.allCases)
    func anEndlessPressureIsConvertedButNotRounded(unit: PressureUnit) {
        let pressure = Measurement(value: .infinity, unit: UnitPressure.kilopascals)
        let expected = Double.infinity

        let actual = unit.rounded(pressure).value

        #expect(actual == expected)
    }

    @Test(arguments: PressureUnit.allCases)
    func aPressureThatIsNotANumberStaysNotANumber(unit: PressureUnit) {
        let pressure = Measurement(value: .nan, unit: UnitPressure.kilopascals)

        let actual = unit.rounded(pressure).value

        #expect(actual.isNaN)
    }
}
