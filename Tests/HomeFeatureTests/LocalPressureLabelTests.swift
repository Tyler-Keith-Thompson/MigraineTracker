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

        let actual = LocalPressureLabel(reading, in: unit, locale: Locale(identifier: "en_US"), deviceName: "iPhone")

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

        let actual = LocalPressureLabel(reading, in: unit, locale: Locale(identifier: "en_US"), deviceName: "iPhone")

        #expect(actual.accessibilityLabel == expected)
    }

    @Test func theNumbersAreWrittenForTheLocaleGiven() {
        let reading = PressureReading(
            pressure: Measurement(value: 84.36, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expected = "Here, by your phone's barometer: 24,91 inHg"

        let actual = LocalPressureLabel(reading, in: .inchesOfMercury, locale: Locale(identifier: "de_DE"), deviceName: "iPhone")

        #expect(actual.text == expected)
    }

    @Test func onAnIPadTheLineAndItsAccessibilityLabelNameTheIPadsBarometer() {
        let reading = PressureReading(
            pressure: Measurement(value: 84.36, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expectedText = "Here, by your iPad's barometer: 24.91 inHg"
        let expectedLabel = "Here, by your iPad's barometer, 24.91 inches of mercury"

        let actual = LocalPressureLabel(reading, in: .inchesOfMercury, locale: Locale(identifier: "en_US"), deviceName: "iPad")

        #expect(actual.text == expectedText)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    @Test(arguments: [
        ("iPhone", "Your phone's barometer reading isn't available: Motion access is off."),
        ("iPad", "Your iPad's barometer reading isn't available: Motion access is off.")
    ])
    func withMotionAccessOffTheLineNamesTheDevicesBarometer(deviceName: String, expected: String) {
        let actual = LocalPressureLabel.motionAccessOff(deviceName: deviceName)

        #expect(actual.text == expected)
        #expect(actual.accessibilityLabel == expected)
    }
}
