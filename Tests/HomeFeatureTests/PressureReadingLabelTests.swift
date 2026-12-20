import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureUnits
import PropertyBased
import Sampling
import Testing
@testable import HomeFeature

// How a pressure converts and rounds is PressureUnits' to pin (PressureUnitsTests); these pin what
// the home screen's label makes of it, in each unit, and the time beside it.
@Suite(.timeLimit(.minutes(1)))
struct PressureReadingLabelTests {
    @Test func standardPressureReadsAs29Point92InchesOfMercury() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expectedPressure = "29.92"
        let expectedUnit = "inHg"

        let actual = PressureReadingLabel(
            reading,
            in: .inchesOfMercury,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC")),
            deviceName: "iPhone"
        )

        #expect(actual.pressure == expectedPressure)
        #expect(actual.unit == expectedUnit)
    }

    @Test func standardPressureReadsAs1013Hectopascals() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expectedPressure = "1013"
        let expectedUnit = "hPa"

        let actual = PressureReadingLabel(
            reading,
            in: .hectopascals,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC")),
            deviceName: "iPhone"
        )

        #expect(actual.pressure == expectedPressure)
        #expect(actual.unit == expectedUnit)
    }

    @Test func theTimeIsAShortTimeInTheTimeZoneGiven() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        // 15:42 UTC is 08:42 in Denver in December (MST, UTC-7).
        let expected = "Updated 8:42\u{202F}AM"

        let actual = PressureReadingLabel(
            reading,
            in: .inchesOfMercury,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "America/Denver")),
            deviceName: "iPhone"
        )

        #expect(actual.updated == expected)
    }

    @Test func theNumbersAndTheTimeAreWrittenForTheLocaleGiven() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expectedPressure = "29,92"
        let expectedTime = "Updated 15:42"

        let actual = PressureReadingLabel(
            reading,
            in: .inchesOfMercury,
            locale: Locale(identifier: "de_DE"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC")),
            deviceName: "iPhone"
        )

        #expect(actual.pressure == expectedPressure)
        #expect(actual.updated == expectedTime)
    }

    @Test(arguments: [
        (PressureUnit.inchesOfMercury, "Air pressure 29.92 inches of mercury, updated 3:42\u{202F}PM"),
        (.hectopascals, "Air pressure 1013 hectopascals, updated 3:42\u{202F}PM")
    ])
    func theAccessibilityLabelSaysThePressureInWordsAndTheTime(unit: PressureUnit, expected: String) throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .weather
        )

        let actual = PressureReadingLabel(
            reading,
            in: unit,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC")),
            deviceName: "iPhone"
        )

        #expect(actual.accessibilityLabel == expected)
    }

    @Test(arguments: [
        (PressureUnit.inchesOfMercury, "Air pressure 29.92 inches of mercury, from your phone's barometer, updated 3:42\u{202F}PM"),
        (.hectopascals, "Air pressure 1013 hectopascals, from your phone's barometer, updated 3:42\u{202F}PM")
    ])
    func theAccessibilityLabelOfABarometerReadingSaysWhereItCameFrom(unit: PressureUnit, expected: String) throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )

        let actual = PressureReadingLabel(
            reading,
            in: unit,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC")),
            deviceName: "iPhone"
        )

        #expect(actual.accessibilityLabel == expected)
    }

    @Test func aBarometerReadingSaysItIsFromThePhonesBarometer() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expected = "From your phone's barometer"

        let actual = PressureReadingLabel(
            reading,
            in: .inchesOfMercury,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC")),
            deviceName: "iPhone"
        )

        #expect(actual.source == expected)
    }

    @Test func onAnIPadABarometerReadingSaysItIsFromTheIPadsBarometer() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expectedSource = "From your iPad's barometer"
        let expectedLabel = "Air pressure 29.92 inches of mercury, from your iPad's barometer, updated 3:42\u{202F}PM"

        let actual = PressureReadingLabel(
            reading,
            in: .inchesOfMercury,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC")),
            deviceName: "iPad"
        )

        #expect(actual.source == expectedSource)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    @Test func aWeatherReadingNamesNoSource() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .weather
        )

        let actual = PressureReadingLabel(
            reading,
            in: .inchesOfMercury,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC")),
            deviceName: "iPhone"
        )

        #expect(actual.source == nil)
    }

    @Test(arguments: [(PressureUnit.inchesOfMercury, "0.00"), (.hectopascals, "0")])
    func aPressureOfZeroReadsAsZero(unit: PressureUnit, expectedPressure: String) throws {
        let reading = PressureReading(
            pressure: Measurement(value: 0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 0),
            source: .barometer
        )
        let expectedTime = "Updated 12:00\u{202F}AM"

        let actual = PressureReadingLabel(
            reading,
            in: unit,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC")),
            deviceName: "iPhone"
        )

        #expect(actual.pressure == expectedPressure)
        #expect(actual.updated == expectedTime)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("The label shows and says the pressure as PressureUnits writes it", .tags(.randomized))
    func theLabelIsThePressureAsWritten() async throws {
        let timeZone = try #require(TimeZone(identifier: "UTC"))
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 500, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let kilopascals = generator.uniform(in: 80 ..< 110)
            let unit = generator.bernoulli(0.5) ? PressureUnit.inchesOfMercury : .hectopascals
            let reading = PressureReading(
                pressure: Measurement(value: kilopascals, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                source: .barometer
            )
            let expected = reading.pressure.formatted(.pressure(in: unit).locale(Locale(identifier: "en_US")))

            let actual = PressureReadingLabel(
                reading,
                in: unit,
                locale: Locale(identifier: "en_US"),
                calendar: Calendar(identifier: .gregorian),
                timeZone: timeZone,
                deviceName: "iPhone"
            )

            #expect(actual.pressure == expected.digits, "seed \(seed)")
            #expect(actual.unit == expected.symbol, "seed \(seed)")
            #expect(actual.accessibilityLabel.hasPrefix("Air pressure \(expected.spoken), "), "seed \(seed)")
        }
    }
}
