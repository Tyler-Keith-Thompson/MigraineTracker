import Foundation
import PressureTrend
import PressureUnits
import Testing
@testable import HomeFeature

// Now, the day "today" names, is 2026-12-15T15:00Z. Times are written in en_US, with
// the narrow no-break space Foundation puts before AM and PM.
@Suite
struct PressureOutlookLabelTests {
    @Test func aFallByTomorrowMorningReadsFallingInInchesOfMercuryByThatTimeTomorrow() throws {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let outlook = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 6.8, unit: .hectopascals), time: now.addingTimeInterval(20 * 3_600))
        )
        let utc = try #require(TimeZone(identifier: "UTC"))
        // 6.8 hPa is 0.2008 inHg.
        let expectedTitle = "Falling 0.20 inHg by 11:00\u{202F}AM tomorrow"
        let expectedLabel = "Forecast: pressure falling 0.20 inches of mercury by 11:00\u{202F}AM tomorrow"

        let actual = PressureOutlookLabel(
            outlook,
            now: now,
            in: .inchesOfMercury,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: utc
        )

        #expect(actual.title == expectedTitle)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    @Test func aRiseLaterTodayReadsRisingInHectopascalsByThatTimeToday() throws {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let outlook = PressureOutlook.rising(
            PressureOutlook.Change(size: Measurement(value: 4.04, unit: .hectopascals), time: now.addingTimeInterval(6 * 3_600))
        )
        let utc = try #require(TimeZone(identifier: "UTC"))
        let expectedTitle = "Rising 4.0 hPa by 9:00\u{202F}PM today"
        let expectedLabel = "Forecast: pressure rising 4.0 hectopascals by 9:00\u{202F}PM today"

        let actual = PressureOutlookLabel(
            outlook,
            now: now,
            in: .hectopascals,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: utc
        )

        #expect(actual.title == expectedTitle)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    @Test func aSteadyDayReadsSteadyForTheNextDay() throws {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let utc = try #require(TimeZone(identifier: "UTC"))
        let expectedTitle = "Steady for the next day"
        let expectedLabel = "Forecast: pressure steady for the next day"

        let actual = PressureOutlookLabel(
            .steady,
            now: now,
            in: .inchesOfMercury,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: utc
        )

        #expect(actual.title == expectedTitle)
        #expect(actual.accessibilityLabel == expectedLabel)
    }

    // 15:00Z is 8:00 AM in Denver, so seven hours on is 3:00 PM that day and eighteen is 2:00 AM the
    // next. In Tokyo 15:00Z is midnight, so seven and twenty-three hours on are still that day, and
    // twenty-four the midnight that starts the next.
    @Test(arguments: [
        ("America/Denver", 7.0, "3:00\u{202F}PM today"),
        ("America/Denver", 18.0, "2:00\u{202F}AM tomorrow"),
        ("Asia/Tokyo", 7.0, "7:00\u{202F}AM today"),
        ("Asia/Tokyo", 23.0, "11:00\u{202F}PM today"),
        ("Asia/Tokyo", 24.0, "12:00\u{202F}AM tomorrow")
    ])
    func todayAndTomorrowAreTheDaysOfTheScreensTimeZone(zone: String, hours: Double, expectedWhen: String) throws {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let outlook = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 3, unit: .hectopascals), time: now.addingTimeInterval(hours * 3_600))
        )
        let timeZone = try #require(TimeZone(identifier: zone))
        let expectedTitle = "Falling 3.0 hPa by \(expectedWhen)"

        let actual = PressureOutlookLabel(
            outlook,
            now: now,
            in: .hectopascals,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: timeZone
        )

        #expect(actual.title == expectedTitle)
    }

    @Test func theNumberIsWrittenForTheLocale() throws {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let outlook = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 6.8, unit: .hectopascals), time: now.addingTimeInterval(20 * 3_600))
        )
        let utc = try #require(TimeZone(identifier: "UTC"))
        let expectedTitle = "Falling 6,8 hPa by 11:00 tomorrow"

        let actual = PressureOutlookLabel(
            outlook,
            now: now,
            in: .hectopascals,
            locale: Locale(identifier: "de_DE"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: utc
        )

        #expect(actual.title == expectedTitle)
    }

    // 00:10 on Dec 21, the low at 03:00 the same morning, though the weather reading was 23:00 on Dec 20.
    @Test func aTimeLaterTheSameDayAsNowJustAfterMidnightIsToday() throws {
        let now = Date(timeIntervalSince1970: 1_797_811_200 + 10 * 60)
        let outlook = PressureOutlook.falling(
            PressureOutlook.Change(size: Measurement(value: 3, unit: .hectopascals), time: Date(timeIntervalSince1970: 1_797_822_000))
        )
        let utc = try #require(TimeZone(identifier: "UTC"))
        let expectedTitle = "Falling 3.0 hPa by 3:00\u{202F}AM today"

        let actual = PressureOutlookLabel(
            outlook,
            now: now,
            in: .hectopascals,
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: utc
        )

        #expect(actual.title == expectedTitle)
    }
}
