import Foundation
import Testing
import WeatherHistory

// `now` is 2026-12-16T15:20Z (1_797_434_400). The forecast API holds hours from the start of the
// GMT day 92 days before today's: 2026-09-15T00:00Z (1_789_430_400).
@Suite
struct BackfillPlanTests {
    @Test func withNoGapsThereAreNoRequests() {
        let now = Date(timeIntervalSince1970: 1_797_434_400)
        let gaps = WeatherGaps(in: DateInterval(start: now.addingTimeInterval(-3_600), end: now), holding: [now, now.addingTimeInterval(-3_600)])
        let expected: [BackfillRequest] = []

        let actual = BackfillPlan(filling: gaps, now: now).requests

        #expect(actual == expected)
    }

    // 10:00 to 15:00 today: the hours from 10:00 to the current one, from 15:00.
    @Test func recentHoursGoToTheForecastInOneRequest() {
        let now = Date(timeIntervalSince1970: 1_797_434_400)
        let ten = Date(timeIntervalSince1970: 1_797_415_200)
        let gaps = WeatherGaps(in: DateInterval(start: ten, end: now), holding: [])
        let expected = [BackfillRequest(interval: DateInterval(start: ten, end: ten.addingTimeInterval(6 * 3_600)), endpoint: .forecast)]

        let actual = BackfillPlan(filling: gaps, now: now).requests

        #expect(actual == expected)
    }

    @Test func hoursOlderThanTheForecastHoldsGoToTheArchive() {
        let now = Date(timeIntervalSince1970: 1_797_434_400)
        // 2026-06-01T00:00Z, a whole day.
        let june = Date(timeIntervalSince1970: 1_780_272_000)
        let gaps = WeatherGaps(in: DateInterval(start: june, duration: 23 * 3_600), holding: [])
        let expected = [BackfillRequest(interval: DateInterval(start: june, duration: 24 * 3_600), endpoint: .archive)]

        let actual = BackfillPlan(filling: gaps, now: now).requests

        #expect(actual == expected)
    }

    // 2026-09-14T20:00Z to 2026-09-15T03:00Z: four hours each side of the forecast's first.
    @Test func aStretchAcrossTheForecastsFirstHourIsSplitThere() {
        let now = Date(timeIntervalSince1970: 1_797_434_400)
        let firstForecastHour = Date(timeIntervalSince1970: 1_789_430_400)
        let gaps = WeatherGaps(
            in: DateInterval(start: firstForecastHour.addingTimeInterval(-4 * 3_600), end: firstForecastHour.addingTimeInterval(3 * 3_600)),
            holding: []
        )
        let expected = [
            BackfillRequest(
                interval: DateInterval(start: firstForecastHour.addingTimeInterval(-4 * 3_600), end: firstForecastHour),
                endpoint: .archive
            ),
            BackfillRequest(interval: DateInterval(start: firstForecastHour, duration: 4 * 3_600), endpoint: .forecast)
        ]

        let actual = BackfillPlan(filling: gaps, now: now).requests

        #expect(actual == expected)
    }

    // The window's first hour is the forecast's first: nothing goes to the archive.
    @Test func theForecastsFirstHourGoesToTheForecast() {
        let now = Date(timeIntervalSince1970: 1_797_434_400)
        let firstForecastHour = Date(timeIntervalSince1970: 1_789_430_400)
        let gaps = WeatherGaps(in: DateInterval(start: firstForecastHour, duration: 0), holding: [])
        let expected = [BackfillRequest(interval: DateInterval(start: firstForecastHour, duration: 3_600), endpoint: .forecast)]

        let actual = BackfillPlan(filling: gaps, now: now).requests

        #expect(actual == expected)
    }

    @Test func theHourBeforeTheForecastsFirstGoesToTheArchive() {
        let now = Date(timeIntervalSince1970: 1_797_434_400)
        let lastArchiveHour = Date(timeIntervalSince1970: 1_789_430_400 - 3_600)
        let gaps = WeatherGaps(in: DateInterval(start: lastArchiveHour, duration: 0), holding: [])
        let expected = [BackfillRequest(interval: DateInterval(start: lastArchiveHour, duration: 3_600), endpoint: .archive)]

        let actual = BackfillPlan(filling: gaps, now: now).requests

        #expect(actual == expected)
    }

    // 10:00, 12:00 and 15:00 today, with the hours between held: one request from 10:00 to 16:00.
    @Test func scatteredGapsWithinOneSpanShareOneRequest() {
        let now = Date(timeIntervalSince1970: 1_797_434_400)
        let ten = Date(timeIntervalSince1970: 1_797_415_200)
        let held = [11, 13, 14].map { ten.addingTimeInterval(Double($0 - 10) * 3_600) }
        let gaps = WeatherGaps(in: DateInterval(start: ten, end: now), holding: held)
        let expected = [BackfillRequest(interval: DateInterval(start: ten, end: ten.addingTimeInterval(6 * 3_600)), endpoint: .forecast)]

        let actual = BackfillPlan(filling: gaps, now: now).requests

        #expect(actual == expected)
    }

    // The first fill: 90 days back to now, all within the forecast's 92.
    @Test func ninetyDaysBackIsOneForecastRequest() {
        let now = Date(timeIntervalSince1970: 1_797_434_400)
        let gaps = WeatherGaps(in: DateInterval(start: now.addingTimeInterval(-90 * 86_400), end: now), holding: [])
        // 2026-09-17T16:00Z, the first hour start after 90 days before now, to the end of 15:00 today.
        let expected = [
            BackfillRequest(
                interval: DateInterval(start: Date(timeIntervalSince1970: 1_789_660_800), end: Date(timeIntervalSince1970: 1_797_436_800)),
                endpoint: .forecast
            )
        ]

        let actual = BackfillPlan(filling: gaps, now: now).requests

        #expect(actual == expected)
    }

    // 2,208 hours are 92 days: the first request takes exactly that many, the next the one after.
    @Test func noRequestCoversMoreThanTheLongestSpan() {
        let now = Date(timeIntervalSince1970: 1_797_434_400)
        // 2025-01-01T00:00Z.
        let start = Date(timeIntervalSince1970: 1_735_689_600)
        let gaps = WeatherGaps(in: DateInterval(start: start, duration: 2_208 * 3_600), holding: [])
        let expected = [
            BackfillRequest(interval: DateInterval(start: start, duration: 2_208 * 3_600), endpoint: .archive),
            BackfillRequest(interval: DateInterval(start: start.addingTimeInterval(2_208 * 3_600), duration: 3_600), endpoint: .archive)
        ]

        let actual = BackfillPlan(filling: gaps, now: now).requests

        #expect(actual == expected)
    }

    @Test func aRequestThatWouldStartPastTheLongestSpanStartsAtTheNextMissingHour() {
        let now = Date(timeIntervalSince1970: 1_797_434_400)
        let start = Date(timeIntervalSince1970: 1_735_689_600)
        let lastInSpan = start.addingTimeInterval(2_207 * 3_600)
        let firstOutside = start.addingTimeInterval(2_300 * 3_600)
        let held = (1 ..< 2_207).map { start.addingTimeInterval(
            Double($0) * 3_600
        ) } + (2_208 ..< 2_300).map { start.addingTimeInterval(Double($0) * 3_600) }
        let gaps = WeatherGaps(in: DateInterval(start: start, end: firstOutside), holding: held)
        let expected = [
            BackfillRequest(interval: DateInterval(start: start, end: lastInSpan.addingTimeInterval(3_600)), endpoint: .archive),
            BackfillRequest(interval: DateInterval(start: firstOutside, duration: 3_600), endpoint: .archive)
        ]

        let actual = BackfillPlan(filling: gaps, now: now).requests

        #expect(actual == expected)
    }
}
