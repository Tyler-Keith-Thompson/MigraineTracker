import BarometerService
import Foundation
import PressureUnits
import Testing
@testable import HomeFeature

@Suite
struct LocalPressureLabelTests {
    @Test(arguments: [
        (PressureUnit.inchesOfMercury, "Here, by your phone's barometer: 24.91 inHg"),
        (.hectopascals, "Here, by your phone's barometer: 844 hPa")
    ])
    func theLineSaysThePressureWhereThePhoneIsInTheUnitGiven(unit: PressureUnit, expected: String) {
        // Denver's pressure at the phone's height: 84.36 kPa.
        let reading = PressureReading(
            pressure: Measurement(value: 84.36, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )

        let actual = LocalPressureLabel(reading, in: unit, locale: Locale(identifier: "en_US"))

        #expect(actual.text == expected)
    }

    @Test(arguments: [
        (PressureUnit.inchesOfMercury, "Here, by your phone's barometer, 24.91 inches of mercury"),
        (.hectopascals, "Here, by your phone's barometer, 844 hectopascals")
    ])
    func theAccessibilityLabelSaysThePressureInWords(unit: PressureUnit, expected: String) {
        let reading = PressureReading(
            pressure: Measurement(value: 84.36, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )

        let actual = LocalPressureLabel(reading, in: unit, locale: Locale(identifier: "en_US"))

        #expect(actual.accessibilityLabel == expected)
    }

    @Test func theNumbersAreWrittenForTheLocaleGiven() {
        let reading = PressureReading(
            pressure: Measurement(value: 84.36, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expected = "Here, by your phone's barometer: 24,91 inHg"

        let actual = LocalPressureLabel(reading, in: .inchesOfMercury, locale: Locale(identifier: "de_DE"))

        #expect(actual.text == expected)
    }
}
