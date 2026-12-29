import Foundation
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// The callout's and the key's times. Noon is 12:00 PM UTC on Tuesday, December 15, 2026.
@Suite struct MomentFormatterTests {
    // Within a day, up to midnight and past it, a moment names the day it starts on once; the spaces
    // between are the formatter's own.
    @Test(arguments: [
        (start: 0.0, hours: 1.0, expected: "Dec 15, 12:00–1:00PM"),
        (start: 0, hours: 12, expected: "Dec 15, 12:00PM–12:00AM"),
        (start: 9, hours: 6, expected: "Dec 15, 9:00PM–3:00AM"),
        (start: 0, hours: 48, expected: "Dec 15–17, 2026")
    ]) func aCompactTimeNamesItsDayOnce(start: Double, hours: Double, expected: String) throws {
        let noon = Date(timeIntervalSince1970: 1_797_336_000)
        let utc = try #require(TimeZone(identifier: "UTC"))
        let sut = MomentFormatter(
            unit: .hectopascals, entries: [], locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: utc,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )

        let actual = sut.compactTime(of: DateInterval(start: noon + start * 3_600, duration: hours * 3_600))

        #expect(actual.filter { !$0.isWhitespace } == expected.filter { !$0.isWhitespace })
    }

    // 5:00 to 6:00 AM UTC is the evening before in Los Angeles, whatever the calendar's own zone is.
    @Test func aCompactTimesDayIsTheScreensZones() throws {
        let noon = Date(timeIntervalSince1970: 1_797_336_000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let sut = try MomentFormatter(
            unit: .hectopascals, entries: [], locale: Locale(identifier: "en_US"), calendar: calendar,
            timeZone: #require(TimeZone(identifier: "America/Los_Angeles")),
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )

        let actual = sut.compactTime(of: DateInterval(start: noon - 13 * 3_600, duration: 3 * 3_600))

        #expect(actual.filter { !$0.isWhitespace } == "Dec14,3:00–6:00PM")
    }
}
