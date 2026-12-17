import BarometerService
import Foundation
import PressureUnits
import Testing
import WatchTransfer
@testable import WatchHomeFeature

// What the watch's screen says of the pressure in each state, worked out by hand for en_US in UTC.
// 2026-12-15T15:00Z is 1_797_346_800: Denver's sea-level 1018 hPa is 30.06 inHg, and its barometer's
// 84.36 kPa is 24.91 inHg.
@Suite
struct WatchPressureLabelTests {
    @Test func beforeAnythingArrivesTheFigureIsAPlaceholder() throws {
        let expected = WatchPressureLabel(
            figure: "--",
            unit: nil,
            caption: "Not read yet",
            accessibilityLabel: "Pressure not read yet",
            trend: nil,
            note: nil
        )

        let actual = WatchPressureLabel(
            .waiting,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual == expected)
    }

    @Test func theBarometersReadingAloneIsTheFigureInInchesOfMercury() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 84.36, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800),
            source: .barometer
        )
        let expected = WatchPressureLabel(
            figure: "24.91",
            unit: "inHg",
            caption: "By your watch's barometer",
            accessibilityLabel: "Air pressure 24.91 inches of mercury, by your watch's barometer",
            trend: nil,
            note: WatchPressureLabel.Note(
                text: "Sea-level pressure shows once your iPhone sends it.",
                accessibilityLabel: "Sea-level pressure shows once your iPhone sends it."
            )
        )

        let actual = WatchPressureLabel(
            .barometer(reading),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual == expected)
    }

    @Test func aReportShowsItsPressureTimeTrendAndTheBarometersReadingUnderIt() throws {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: -2.44, unit: .hectopascals),
            unit: .inchesOfMercury
        )
        let reading = PressureReading(
            pressure: Measurement(value: 84.36, unit: .kilopascals),
            timestamp: hour.addingTimeInterval(1_200),
            source: .barometer
        )
        let expected = WatchPressureLabel(
            figure: "30.06",
            unit: "inHg",
            caption: "Sea level at 3:00\u{202F}PM",
            accessibilityLabel: "Sea-level pressure 30.06 inches of mercury, at 3:00\u{202F}PM",
            trend: WatchPressureLabel.Trend(
                symbolName: "arrow.down.circle.fill",
                title: "Falling fast",
                change: "-0.07 inHg in 3 hours",
                accessibilityLabel: "Pressure falling fast, -0.07 inches of mercury in 3 hours"
            ),
            note: WatchPressureLabel.Note(
                text: "Here, by your watch: 24.91 inHg",
                accessibilityLabel: "Here, by your watch's barometer, 24.91 inches of mercury"
            )
        )

        let actual = WatchPressureLabel(
            .report(report, barometer: reading, now: hour.addingTimeInterval(1_200)),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual == expected)
    }

    @Test func aReportInHectopascalsWithNoBarometerReadingHasNoLineUnderIt() throws {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: Measurement(value: 1.2, unit: .hectopascals),
            unit: .hectopascals
        )
        let expected = WatchPressureLabel(
            figure: "1018",
            unit: "hPa",
            caption: "Sea level at 3:00\u{202F}PM",
            accessibilityLabel: "Sea-level pressure 1018 hectopascals, at 3:00\u{202F}PM",
            trend: WatchPressureLabel.Trend(
                symbolName: "arrow.up",
                title: "Rising",
                change: "+1.2 hPa in 3 hours",
                accessibilityLabel: "Pressure rising, +1.2 hectopascals in 3 hours"
            ),
            note: nil
        )

        let actual = WatchPressureLabel(
            .report(report, barometer: nil, now: hour),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual == expected)
    }

    @Test func aReportWithNoChangeSaysThereIsNoTrendYet() throws {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: nil,
            unit: .hectopascals
        )
        let expected = WatchPressureLabel.Trend(
            symbolName: nil,
            title: "No trend yet",
            change: nil,
            accessibilityLabel: "No pressure trend yet"
        )

        let actual = WatchPressureLabel(
            .report(report, barometer: nil, now: hour),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        ).trend

        #expect(actual == expected)
    }

    @Test func aReportExactlyThreeHoursOldStillGivesItsTime() throws {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: nil,
            unit: .hectopascals
        )
        let expected = "Sea level at 3:00\u{202F}PM"

        let actual = WatchPressureLabel(
            .report(report, barometer: nil, now: hour.addingTimeInterval(3 * 3_600)),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        ).caption

        #expect(actual == expected)
    }

    @Test func aReportOlderThanThreeHoursSaysHowOldItIs() throws {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: nil,
            unit: .hectopascals
        )
        let expectedCaption = "Sea level, 4 hours ago"
        let expectedLabel = "Sea-level pressure 1018 hectopascals, from 4 hours ago"

        let actual = WatchPressureLabel(
            .report(report, barometer: nil, now: hour.addingTimeInterval(4 * 3_600)),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        )

        #expect(actual.caption == expectedCaption)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    @Test func aReportDaysOldSaysSoInDays() throws {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: nil,
            unit: .hectopascals
        )
        let expected = "Sea level, 2 days ago"

        let actual = WatchPressureLabel(
            .report(report, barometer: nil, now: hour.addingTimeInterval(2 * 24 * 3_600)),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        ).caption

        #expect(actual == expected)
    }

    // The barometer's reading under a report takes the report's unit.
    @Test func theBarometersReadingUnderAReportIsInTheReportsUnit() throws {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: nil,
            unit: .hectopascals
        )
        let reading = PressureReading(pressure: Measurement(value: 84.36, unit: .kilopascals), timestamp: hour, source: .barometer)
        let expected = WatchPressureLabel.Note(
            text: "Here, by your watch: 844 hPa",
            accessibilityLabel: "Here, by your watch's barometer, 844 hectopascals"
        )

        let actual = WatchPressureLabel(
            .report(report, barometer: reading, now: hour),
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC"))
        ).note

        #expect(actual == expected)
    }
}
