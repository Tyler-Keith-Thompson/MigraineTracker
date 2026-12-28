import Foundation
import HealthService
import HealthTimelineModule
import MigraineLog
import PressureUnits
import SwiftUI
import Testing
@testable import HistoryFeature
@testable import PressureTimelineModule

// The words, the marks and the bars of the sleep and the heart rate variability on the chart of all the
// weather, without a screen.
// Midnight is the start of Saturday, December 19, 2026, in UTC, and now is 3:00 PM that day.
@Suite
struct HealthSeriesTests {
    @Test func aNightAndADayAreWrittenAndSpokenWithTheirDates() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let utc = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let span = DateInterval(start: midnight.addingTimeInterval(-6 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let samples = HealthSamples([
            .sleep: [
                HealthSample(start: midnight.addingTimeInterval(-3_600), end: midnight.addingTimeInterval(6.2 * 3_600), value: 1),
                HealthSample(start: midnight.addingTimeInterval(-2 * 86_400), end: midnight.addingTimeInterval(-2 * 86_400 + 5 * 3_600), value: 1)
            ],
            .heartRateVariability: [HealthSample(start: midnight, end: midnight.addingTimeInterval(3_600), value: 47.6)]
        ])
        let health = HistoryHealth(period: .week, timeline: HealthTimeline(samples, over: span, calendar: calendar))
        let moment = PressureMoment(
            interval: DateInterval(start: midnight.addingTimeInterval(9 * 3_600), duration: 3_600),
            readings: [], conditions: [], migraines: [], isGapEdge: false
        )

        let sut = MomentFormatter(
            unit: .hectopascals, entries: [], locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: utc,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )
        let series = health.series(over: .week)
        let sleep = try #require(series.first)
        let heart = try #require(series.last)

        #expect(series.map(\.quantity) == [.sleep, .heartRateVariability])
        #expect(sut.value(of: sleep, at: nil) == "7\u{00A0}h 12\u{00A0}min")
        #expect(sut.time(of: sleep, at: nil) == "Dec 19")
        #expect(sut.value(of: heart, at: moment) == "48\u{00A0}ms")
        #expect(sut.time(of: heart, at: moment) == "Dec 19")
        #expect(sut.spoken(sleep, at: moment) == "Sleep 7 hours 12 minutes, night to December 19.")
        #expect(sut.spoken(heart, at: moment) == "Heart rate variability 48 milliseconds, December 19.")
        #expect(sut.summary(of: sleep) == "Latest 7 hours 12 minutes, night to December 19. From 5 hours to 7 hours 12 minutes.")
        #expect(sut.summary(of: heart) == "Latest 48 milliseconds, December 19. At 48 milliseconds.")
        #expect(health.series(over: .month).isEmpty)
    }

    // The names' order and words are the locale's, and the hour of day the day turns at the zone's: the night
    // ends at 10:00 PM on the 18th in Los Angeles.
    @Test func theDatesAreInThePersonsLocaleAndTimeZone() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let span = DateInterval(start: midnight.addingTimeInterval(-6 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let samples = HealthSamples([.sleep: [HealthSample(start: midnight, end: midnight.addingTimeInterval(6 * 3_600), value: 1)]])
        let health = HistoryHealth(period: .week, timeline: HealthTimeline(samples, over: span, calendar: calendar))

        let sut = MomentFormatter(
            unit: .hectopascals, entries: [], locale: Locale(identifier: "en_GB"), calendar: calendar, timeZone: zone,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )
        let sleep = try #require(health.series(over: .week).first)

        #expect(sut.time(of: sleep, at: nil) == "18 Dec")
    }

    @Test func aMomentWithNoNightAndNoDaysReadingSaysSo() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let utc = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let span = DateInterval(start: midnight.addingTimeInterval(-6 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = [HealthSample(start: midnight, end: midnight.addingTimeInterval(6 * 3_600), value: 50)]
        let samples = HealthSamples([.sleep: recorded, .heartRateVariability: recorded])
        let health = HistoryHealth(period: .week, timeline: HealthTimeline(samples, over: span, calendar: calendar))
        let moment = PressureMoment(
            interval: DateInterval(start: midnight.addingTimeInterval(-3_600), duration: 3_600),
            readings: [], conditions: [], migraines: [], isGapEdge: false
        )

        let sut = MomentFormatter(
            unit: .hectopascals, entries: [], locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: utc,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )
        let series = health.series(over: .week)

        #expect(series.map { sut.value(of: $0, at: moment) } == ["No reading", "No reading"])
        #expect(series.map { sut.time(of: $0, at: moment) } == [nil, nil])
        #expect(series.map { sut.spoken($0, at: moment) } == ["Sleep, no reading.", "Heart rate variability, no reading."])
    }

    // By the week over a hundred days: 6 and 8 hours in the week of the 6th, and this week's one night
    // of 5 up to today, the 19th.
    @Test func aWeeksMeanSaysItIsAnAverageAndItsDates() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let utc = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        calendar.firstWeekday = 1
        let span = DateInterval(start: midnight.addingTimeInterval(-100 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        func recorded(day: Double, hours: Double) -> HealthSample {
            let start = midnight.addingTimeInterval(day * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval(hours * 3_600), value: hours * 10)
        }
        let nights = [recorded(day: -12, hours: 6), recorded(day: -9, hours: 8), recorded(day: -3, hours: 5)]
        let samples = HealthSamples([.sleep: nights, .heartRateVariability: nights])
        let health = HistoryHealth(period: .all, timeline: HealthTimeline(samples, over: span, calendar: calendar))
        let moment = PressureMoment(
            interval: DateInterval(start: midnight.addingTimeInterval(-10 * 86_400), duration: 43_200),
            readings: [], conditions: [], migraines: [], isGapEdge: false
        )

        let sut = MomentFormatter(
            unit: .hectopascals, entries: [], locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: utc,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )
        let series = health.series(over: .all)
        let sleep = try #require(series.first)
        let heart = try #require(series.last)

        // The interval style writes thin spaces about its dash.
        #expect(sut.value(of: sleep, at: moment) == "7\u{00A0}h")
        #expect(sut.time(of: sleep, at: moment) == "average, Dec 6\u{2009}–\u{2009}12")
        #expect(sut.time(of: heart, at: nil) == "average, Dec 13\u{2009}–\u{2009}19")
        #expect(sut.spoken(sleep, at: moment) == "Sleep 7 hours, average a night, December 6\u{2009}–\u{2009}12, 2026.")
        #expect(sut.spoken(heart, at: moment) == "Heart rate variability 70 milliseconds, average a day, December 6\u{2009}–\u{2009}12, 2026.")
    }

    @Test(arguments: [
        (0.004, "0\u{00A0}min", "0 minutes"), (1.0 / 60, "1\u{00A0}min", "1 minute"), (0.9999, "1\u{00A0}h", "1 hour"),
        (1.5, "1\u{00A0}h 30\u{00A0}min", "1 hour 30 minutes"), (8, "8\u{00A0}h", "8 hours")
    ])
    func aSleepIsWrittenToTheMinute(hours: Double, expectedWritten: String, expectedSpoken: String) {
        let locale = Locale(identifier: "en_US")

        #expect(HealthSeries.Quantity.sleep.written(hours, locale: locale) == expectedWritten)
        #expect(HealthSeries.Quantity.sleep.spoken(hours, locale: locale) == expectedSpoken)
    }

    // Sleep from zero, as a bar's height is read from its foot; the heart rate variability from its own
    // lowest to its highest.
    @Test(arguments: [([7.6, 6], 0 ... 7.6, 60 ... 76), ([0.5], 0 ... 0.5, 5 ... 5)])
    func theExtremesAreZeroToTheLongestNightAndTheLowestToTheHighestVariability(
        hours: [Double], expectedSleep: ClosedRange<Double>, expectedHeart: ClosedRange<Double>
    ) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-6 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = hours.enumerated().map { day, hours in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval(hours * 3_600), value: hours * 10)
        }
        let timeline = HealthTimeline(HealthSamples([.sleep: recorded, .heartRateVariability: recorded]), over: span, calendar: calendar)

        let sleep = HealthSeries(quantity: .sleep, timeline: timeline)
        let heart = HealthSeries(quantity: .heartRateVariability, timeline: timeline)

        #expect(sleep.extremes == expectedSleep)
        #expect(heart.extremes == expectedHeart)
    }

    // Nights of 6 hours on the 17th and the 19th and none on the 18th: two bars from when each began to
    // when it ended, and nothing between, never a bar at zero. A level stands in a tenth of its day from
    // the day's ends, today's from now.
    @Test func aMissingNightOrDayIsAGapRatherThanZero() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-6 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let earlier = midnight.addingTimeInterval(-2 * 86_400)
        let recorded = [earlier, midnight].map { HealthSample(start: $0, end: $0.addingTimeInterval(6 * 3_600), value: 50) }
        let timeline = HealthTimeline(HealthSamples([.sleep: recorded, .heartRateVariability: recorded]), over: span, calendar: calendar)
        let expectedSleep = [
            HealthSeries.Bar(start: earlier, end: earlier.addingTimeInterval(6 * 3_600), value: 6),
            HealthSeries.Bar(start: midnight, end: midnight.addingTimeInterval(6 * 3_600), value: 6)
        ]
        let expectedHeart = [
            HealthSeries.Bar(start: earlier.addingTimeInterval(8_640), end: earlier.addingTimeInterval(9 * 8_640), value: 50),
            HealthSeries.Bar(start: midnight.addingTimeInterval(5_400), end: midnight.addingTimeInterval(9 * 5_400), value: 50)
        ]

        let sleep = HealthSeries(quantity: .sleep, timeline: timeline)
        let heart = HealthSeries(quantity: .heartRateVariability, timeline: timeline)

        #expect(sleep.bars(within: span.start ... span.end) == expectedSleep)
        #expect(heart.bars(within: span.start ... span.end) == expectedHeart)
        #expect(sleep.points.map(\.value) == [6, 6])
    }

    // The plot can start after a night began, or after it ended, as when an older reading is still shown.
    @Test func aBarIsCutToThePlotsTimesAndOneOutsideThemIsLeftOut() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-6 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let night = HealthSample(start: midnight, end: midnight.addingTimeInterval(6 * 3_600), value: 1)

        let sut = HealthSeries(quantity: .sleep, timeline: HealthTimeline(HealthSamples([.sleep: [night]]), over: span, calendar: calendar))

        #expect(sut.bars(within: midnight.addingTimeInterval(7_200) ... span.end) == [
            HealthSeries.Bar(start: midnight.addingTimeInterval(7_200), end: midnight.addingTimeInterval(6 * 3_600), value: 6)
        ])
        #expect(sut.bars(within: midnight.addingTimeInterval(6 * 3_600) ... span.end).isEmpty)
    }

    // The span starts at noon on the 17th: the night that ended that morning is told there and not drawn, and
    // alone it makes no series.
    @Test func aNightBeforeTheSpanMakesNoSeries() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-1.5 * 86_400), end: midnight)
        let night = HealthSample(start: midnight.addingTimeInterval(-2 * 86_400), end: midnight.addingTimeInterval(-1.75 * 86_400), value: 1)
        let timeline = HealthTimeline(HealthSamples([.sleep: [night]]), over: span, calendar: calendar)

        let sut = HistoryHealth(period: .day, timeline: timeline)

        #expect(timeline.night(at: span.start) != nil)
        #expect(sut.series(over: .day).isEmpty)
    }
}
