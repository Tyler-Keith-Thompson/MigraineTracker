import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import HomeFeature

@Suite(.timeLimit(.minutes(1)))
struct PressureReadingLabelTests {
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
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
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
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "America/Denver"))
        )

        #expect(actual.updated == expected)
    }

    @Test func theTimeIsWrittenForTheLocaleGiven() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expected = "Updated 15:42"

        let actual = PressureReadingLabel(
            reading,
            locale: Locale(identifier: "en_GB"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.updated == expected)
    }

    @Test func theAccessibilityLabelSaysThePressureInWordsAndTheTime() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expected = "Air pressure 1013 hectopascals, updated 3:42\u{202F}PM"

        let actual = PressureReadingLabel(
            reading,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.accessibilityLabel == expected)
    }

    @Test func aPressureOf1000HectopascalsOrMoreHasNoGroupingSeparator() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 1_050, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expectedPressure = "1050"
        let expectedLabel = "Air pressure 1050 hectopascals, updated 3:42\u{202F}PM"

        let actual = PressureReadingLabel(
            reading,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.pressure == expectedPressure)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    @Test func halfAHectopascalRoundsUp() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 1_012.5, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expected = "1013"

        let actual = PressureReadingLabel(
            reading,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.pressure == expected)
    }

    @Test func justUnderHalfAHectopascalRoundsDown() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 1_012.49, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        let expected = "1012"

        let actual = PressureReadingLabel(
            reading,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.pressure == expected)
    }

    @Test func aPressureOfZeroReadsAsZero() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 0),
            source: .barometer
        )
        let expectedPressure = "0"
        let expectedTime = "Updated 12:00\u{202F}AM"

        let actual = PressureReadingLabel(
            reading,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.pressure == expectedPressure)
        #expect(actual.updated == expectedTime)
    }

    @Test func aPressureInInchesOfMercuryIsShownInHectopascals() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 29.92, unit: .inchesOfMercury),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        // 29.92 inHg is 1013.21 hPa.
        let expected = "1013"

        let actual = PressureReadingLabel(
            reading,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.pressure == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("The pressure is the reading's hectopascals rounded half away from zero", .tags(.randomized))
    func thePressureIsTheRoundedHectopascals() async throws {
        let timeZone = try #require(TimeZone(identifier: "UTC"))
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 500, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let kilopascals = generator.uniform(in: 80 ..< 110)
            let reading = PressureReading(
                pressure: Measurement(value: kilopascals, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                source: .barometer
            )
            let hectopascals = Measurement(value: kilopascals, unit: UnitPressure.kilopascals).converted(to: .hectopascals).value
            let expected = String(Int(hectopascals.rounded(.toNearestOrAwayFromZero)))

            let actual = PressureReadingLabel(
                reading,
                locale: Locale(identifier: "en_US"),
                calendar: Calendar(identifier: .gregorian),
                timeZone: timeZone
            )

            #expect(actual.pressure == expected, "seed \(seed)")
            #expect(actual.accessibilityLabel.hasPrefix("Air pressure \(expected) hectopascals, "), "seed \(seed)")
        }
    }
}
