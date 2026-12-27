import BarometerService
import Foundation
import PressureTrend
import PressureUnits
import Testing
@testable import SiriIntents

// Every sentence about the pressure, in both units and on both clocks. Now is 2026-12-16 15:30 UTC,
// 1_797_435_000; the weather's hours are 1_797_433_200 (15:00) and 1_797_422_400 (12:00).
@Suite
struct PressureWordsTests {
    /// The pressure three hours before 1013.25 hPa, in hectopascals, and what Siri says of the change
    /// in a unit and a locale.
    struct Trend: Sendable {
        let unit: PressureUnit
        let locale: String
        let threeHoursAgo: Double
        let sentence: String
    }

    private static let trends = [
        Trend(
            unit: .inchesOfMercury, locale: "en_US", threeHoursAgo: 1_014.95,
            sentence: "The pressure is 29.92 inches of mercury and falling, down 0.05 inches of mercury in 3 hours. "
                + "The forecast has it falling 0.20 inches of mercury by 2:00\u{202F}PM tomorrow."
        ),
        Trend(
            unit: .hectopascals, locale: "en_GB", threeHoursAgo: 1_014.95,
            sentence: "The pressure is 1013 hectopascals and falling, down 1.7 hectopascals in 3 hours. "
                + "The forecast has it falling 6.8 hectopascals by 14:00 tomorrow."
        ),
        Trend(
            unit: .hectopascals, locale: "en_US", threeHoursAgo: 1_016.25,
            sentence: "The pressure is 1013 hectopascals and falling fast, down 3.0 hectopascals in 3 hours. "
                + "The forecast has it falling 6.8 hectopascals by 2:00\u{202F}PM tomorrow."
        ),
        Trend(
            unit: .hectopascals, locale: "en_US", threeHoursAgo: 1_010.25,
            sentence: "The pressure is 1013 hectopascals and rising, up 3.0 hectopascals in 3 hours. "
                + "The forecast has it falling 6.8 hectopascals by 2:00\u{202F}PM tomorrow."
        ),
        Trend(
            unit: .hectopascals, locale: "en_US", threeHoursAgo: 1_013.25,
            sentence: "The pressure is 1013 hectopascals and steady, with no change in 3 hours. "
                + "The forecast has it falling 6.8 hectopascals by 2:00\u{202F}PM tomorrow."
        )
    ]

    @Test(arguments: trends)
    func thePressureItsTrendAndTheDayAhead(expected: Trend) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let latest = PressureReading(
            pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 1_797_433_200), source: .weather
        )
        let earlier = PressureReading(
            pressure: Measurement(value: expected.threeHoursAgo, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_422_400),
            source: .weather
        )
        let outlook = PressureOutlook.falling(PressureOutlook.Change(
            size: Measurement(value: 6.8, unit: .hectopascals), time: Date(timeIntervalSince1970: 1_797_516_000)
        ))

        let actual = PressureWords(unit: expected.unit, locale: Locale(identifier: expected.locale), calendar: calendar).sentence(
            latest,
            tendency: PressureTendency(readings: [earlier, latest], at: latest.timestamp),
            outlook: outlook,
            now: Date(timeIntervalSince1970: 1_797_435_000)
        )

        #expect(actual == expected.sentence)
    }

    @Test(arguments: [
        (PressureOutlook.steady, "The forecast has it steady for the next day."),
        (.rising(PressureOutlook.Change(
            size: Measurement(value: 4, unit: .hectopascals), time: Date(timeIntervalSince1970: 1_797_454_800)
        )), "The forecast has it rising 4.0 hectopascals by 9:00\u{202F}PM today.")
    ])
    func theDayAheadSaysTodayOrThatItIsSteady(outlook: PressureOutlook, expected: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let latest = PressureReading(
            pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 1_797_433_200), source: .weather
        )

        let actual = PressureWords(unit: .hectopascals, locale: Locale(identifier: "en_US"), calendar: calendar).sentence(
            latest,
            tendency: PressureTendency(readings: [latest], at: latest.timestamp),
            outlook: outlook,
            now: Date(timeIntervalSince1970: 1_797_435_000)
        )

        #expect(actual == "The pressure is 1013 hectopascals. There isn't enough weather from the 3 hours before it to tell the trend. \(expected)")
    }

    // Three hours old to the second is still told as now; a second more, and its age comes first.
    @Test func aReadingOverThreeHoursOldIsToldWithItsAge() {
        let words = PressureWords(unit: .inchesOfMercury, locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian))
        let latest = PressureReading(
            pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 1_797_433_200), source: .weather
        )
        let tendency = PressureTendency(readings: [latest], at: latest.timestamp)
        let threeHours = latest.timestamp.addingTimeInterval(3 * 3_600)

        let fresh = words.sentence(latest, tendency: tendency, outlook: nil, now: threeHours)
        let old = words.sentence(latest, tendency: tendency, outlook: nil, now: threeHours.addingTimeInterval(1))
        let older = words.sentence(latest, tendency: tendency, outlook: nil, now: threeHours.addingTimeInterval(2.5 * 3_600))

        let trend = "There isn't enough weather from the 3 hours before it to tell the trend."
        #expect(fresh == "The pressure is 29.92 inches of mercury. \(trend)")
        #expect(old == "The newest weather is 3 hours old. The pressure was 29.92 inches of mercury. \(trend)")
        #expect(older == "The newest weather is 5 hours old. The pressure was 29.92 inches of mercury. \(trend)")
    }

    // Told in the past with its time, and its day once it isn't today's, never as here and now.
    @Test func withNoWeatherTheBarometerIsToldOrThatThereIsNothing() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let words = PressureWords(unit: .hectopascals, locale: Locale(identifier: "en_US"), calendar: calendar)
        let barometer = PressureReading(
            pressure: Measurement(value: 988.4, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 1_797_433_200), source: .barometer
        )

        let fresh = words.sentence(barometer: barometer, needsLocation: false, now: barometer.timestamp)
        let old = words.sentence(barometer: barometer, needsLocation: true, now: barometer.timestamp.addingTimeInterval(10 * 3_600))
        let none = words.sentence(barometer: nil, needsLocation: false, now: barometer.timestamp)
        let nowhere = words.sentence(barometer: nil, needsLocation: true, now: barometer.timestamp)

        #expect(fresh == "There's no weather from the last day yet. The barometer read 988 hectopascals at 3:00\u{202F}PM.")
        #expect(old == "There's no weather from the last day yet. Headfront doesn't know where you are yet, so it can't get the weather. "
            + "The barometer read 988 hectopascals yesterday at 3:00\u{202F}PM.")
        #expect(none == "Headfront has no pressure reading from the last day yet. Open it while you're online to get one.")
        #expect(nowhere == "Headfront has no pressure reading from the last day yet. It doesn't know where you are yet, so it can't get the weather.")
    }
}
