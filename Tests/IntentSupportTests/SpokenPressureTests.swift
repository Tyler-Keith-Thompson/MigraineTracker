import Foundation
import IntentSupport
import PressureUnits
import Testing

@Suite
struct SpokenPressureTests {
    /// A change over three hours in hectopascals, and what Siri says of 1013.25 hPa with it.
    struct Spoken: Sendable {
        let unit: PressureUnit
        let locale: String
        let change: Double?
        let sentence: String
    }

    private static let spoken = [
        Spoken(
            unit: .inchesOfMercury, locale: "en_US", change: -1.7,
            sentence: "The pressure is 29.92 inches of mercury and falling, down 0.05 inches of mercury in 3 hours."
        ),
        Spoken(
            unit: .hectopascals, locale: "en_US", change: -3,
            sentence: "The pressure is 1013 hectopascals and falling fast, down 3.0 hectopascals in 3 hours."
        ),
        Spoken(
            unit: .hectopascals, locale: "de_DE", change: 3,
            sentence: "The pressure is 1013 Hektopascal and rising, up 3,0 Hektopascal in 3 hours."
        ),
        Spoken(
            unit: .hectopascals, locale: "en_US", change: 0.2,
            sentence: "The pressure is 1013 hectopascals and steady, up 0.2 hectopascals in 3 hours."
        ),
        Spoken(
            unit: .hectopascals, locale: "en_US", change: 0,
            sentence: "The pressure is 1013 hectopascals and steady, with no change in 3 hours."
        ),
        Spoken(
            unit: .inchesOfMercury, locale: "en_US", change: nil,
            sentence: "The pressure is 29.92 inches of mercury. There isn't enough weather from the 3 hours before it to tell the trend."
        )
    ]

    @Test(arguments: spoken)
    func thePressureIsSaidInThePersonsUnitWithItsTrendAndChange(expected: Spoken) {
        let timestamp = Date(timeIntervalSince1970: 1_797_433_200)
        let sut = SpokenPressure(unit: expected.unit, locale: Locale(identifier: expected.locale))

        let actual = sut.sentence(
            Measurement(value: 1_013.25, unit: .hectopascals),
            at: timestamp,
            threeHourChange: expected.change.map { Measurement(value: $0, unit: .hectopascals) },
            now: timestamp
        )

        #expect(actual == expected.sentence)
    }

    @Test func anOldPressureIsSaidInThePastAfterItsAge() {
        let timestamp = Date(timeIntervalSince1970: 1_797_433_200)
        let sut = SpokenPressure(unit: .hectopascals, locale: Locale(identifier: "en_US"))

        let actual = sut.sentence(
            Measurement(value: 1_013.25, unit: .hectopascals),
            at: timestamp,
            threeHourChange: Measurement(value: -1.7, unit: .hectopascals),
            now: timestamp.addingTimeInterval(18_000)
        )

        #expect(actual == "The newest weather is 5 hours old. The pressure was 1013 hectopascals and falling, down 1.7 hectopascals in 3 hours.")
    }
}
