import Foundation
import HealthService
import Testing
@testable import HealthTimelineModule

// Hand-worked nights and days. Spans end at now, Tuesday, December 15, 2026, 3:00 PM UTC, in a
// Gregorian calendar at UTC whose week starts on Sunday, unless a test says otherwise. Hours count from
// midnight at the start of that day, so -2 is 10:00 PM on Monday. See HealthTimelinePropertyTests.swift
// for the naive reference.
@Suite
struct HealthTimelineTests {
    // 10:30 PM to 2:00 AM and 2:40 AM to 6:30 AM: one night, 3.5 h and 3 h 50 min asleep.
    @Test func aNightRunsFromItsFirstRecordToItsLastAndCountsTheTimeAsleep() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-6 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let samples = HealthSamples([.sleep: [
            HealthSample(start: midnight.addingTimeInterval(9_600), end: midnight.addingTimeInterval(23_400), value: 1),
            HealthSample(start: midnight.addingTimeInterval(-5_400), end: midnight.addingTimeInterval(7_200), value: 1)
        ]])
        let expectedInterval = DateInterval(start: midnight.addingTimeInterval(-5_400), end: midnight.addingTimeInterval(23_400))
        let expectedDay = DateInterval(start: midnight, duration: 86_400)
        let expectedHours = 26_400.0 / 3_600

        let sut = HealthTimeline(samples, over: span, calendar: calendar)

        let night = try #require(sut.nights.first)
        #expect(sut.nights.count == 1)
        #expect(sut.grain == .day)
        #expect(night.interval == expectedInterval)
        #expect(night.drawn == expectedInterval)
        #expect(night.days == expectedDay)
        #expect(night.value == expectedHours)
        #expect(sut.heartRateVariability.isEmpty)
    }

    @Test func noSamplesGiveNoNightAndNoDay() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))

        let sut = HealthTimeline(HealthSamples(), over: DateInterval(start: midnight, duration: 3_600), calendar: calendar)

        #expect(sut.nights.isEmpty)
        #expect(sut.heartRateVariability.isEmpty)
        #expect(sut.night(at: midnight) == nil)
        #expect(sut.heartRateVariability(at: midnight) == nil)
    }

    // The watch's stages and the phone's record of one night: 11:00 PM to 7:00 AM once, not twice.
    @Test func overlappingRecordsAreCountedOnce() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-86_400), end: midnight.addingTimeInterval(15 * 3_600))
        func asleep(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(from * 3_600), end: midnight.addingTimeInterval(to * 3_600), value: 1)
        }

        let sut = HealthTimeline(HealthSamples([.sleep: [asleep(-1, 7), asleep(0, 3), asleep(3, 6), asleep(0, 3)]]), over: span, calendar: calendar)

        #expect(sut.nights.map(\.value) == [8])
    }

    // Two sessions end on the 15th: the night of 7 hours and an afternoon nap of 1, five hours later.
    @Test func aNapDoesNotStandForTheNight() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-86_400), end: midnight.addingTimeInterval(15 * 3_600))
        func asleep(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(from * 3_600), end: midnight.addingTimeInterval(to * 3_600), value: 1)
        }

        let sut = HealthTimeline(HealthSamples([.sleep: [asleep(13, 14), asleep(0, 7)]]), over: span, calendar: calendar)

        #expect(sut.nights.map(\.value) == [7])
        #expect(sut.nights.map(\.interval.end) == [midnight.addingTimeInterval(7 * 3_600)])
    }

    @Test func ofTwoSessionsOfOneLengthTheLaterIsTheNight() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-86_400), end: midnight.addingTimeInterval(15 * 3_600))
        func asleep(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(from * 3_600), end: midnight.addingTimeInterval(to * 3_600), value: 1)
        }

        let sut = HealthTimeline(HealthSamples([.sleep: [asleep(1, 4), asleep(8, 11)]]), over: span, calendar: calendar)

        #expect(sut.nights.map(\.interval.start) == [midnight.addingTimeInterval(8 * 3_600)])
    }

    // Exactly two hours apart are two sessions; a second less and they are one.
    @Test(arguments: [(7_200.0, 3.0), (7_199.0, 5.0)])
    func recordsTwoHoursApartAreTwoSessions(gap: Double, expectedHours: Double) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let samples = HealthSamples([.sleep: [
            HealthSample(start: midnight, end: midnight.addingTimeInterval(7_200), value: 1),
            HealthSample(start: midnight.addingTimeInterval(7_200 + gap), end: midnight.addingTimeInterval(18_000 + gap), value: 1)
        ]])

        let sut = HealthTimeline(samples, over: span, calendar: calendar)

        #expect(sut.nights.map(\.value) == [expectedHours])
    }

    // Asleep since 1:00 PM at 3:00 PM, in a record that says until 5:00 PM: two hours so far. One that
    // starts at now, or after, isn't there yet.
    @Test func aSessionPastNowIsAsLongAsItIsRecordedSoFar() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let now = midnight.addingTimeInterval(15 * 3_600)
        let span = DateInterval(start: midnight.addingTimeInterval(-86_400), end: now)
        func asleep(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(from * 3_600), end: midnight.addingTimeInterval(to * 3_600), value: 1)
        }

        let sut = HealthTimeline(HealthSamples([.sleep: [asleep(13, 17), asleep(15, 20), asleep(16, 21)]]), over: span, calendar: calendar)

        #expect(sut.nights.map(\.value) == [2])
        #expect(sut.nights.map(\.interval.end) == [now])
    }

    // Not a number, ending before it starts, and before the distant past; a record of no length is no night.
    @Test func damagedSamplesAndASessionOfNoLengthGiveNothing() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let six = midnight.addingTimeInterval(6 * 3_600)
        let damaged = [
            HealthSample(start: midnight, end: six, value: .nan),
            HealthSample(start: midnight, end: six, value: .infinity),
            HealthSample(start: six, end: midnight, value: 1),
            HealthSample(start: Date.distantPast.addingTimeInterval(-1), end: six, value: 1),
            HealthSample(start: midnight, end: Date.distantFuture.addingTimeInterval(1), value: 1)
        ]
        let noLength = HealthSample(start: six, end: six, value: 1)

        let sut = HealthTimeline(HealthSamples([.sleep: damaged + [noLength], .heartRateVariability: damaged]), over: span, calendar: calendar)

        #expect(sut.nights.isEmpty)
        #expect(sut.heartRateVariability.isEmpty)
    }

    // The 14th: 40 and 50 ms, the later begun at 11:00 PM and over at midnight; the 15th: 61. The 13th
    // has none, so no mark.
    @Test func aDaysHeartRateVariabilityIsTheMeanOfTheSamplesThatBeganInIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let now = midnight.addingTimeInterval(15 * 3_600)
        let span = DateInterval(start: midnight.addingTimeInterval(-3 * 86_400), end: now)
        func hour(_ hour: Double, _ value: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(hour * 3_600), end: midnight.addingTimeInterval((hour + 1) * 3_600), value: value)
        }
        let samples = HealthSamples([.heartRateVariability: [hour(0, 61), hour(-20, 40), hour(-1, 50), hour(-70, 30), hour(15, 900)]])
        let expectedDays = [-3.0, -1, 0].map { DateInterval(start: midnight.addingTimeInterval($0 * 86_400), duration: 86_400) }

        let sut = HealthTimeline(samples, over: span, calendar: calendar)

        #expect(sut.heartRateVariability.map(\.days) == expectedDays)
        #expect(sut.heartRateVariability.map(\.value) == [30, 45, 61])
        // Today up to now.
        #expect(sut.heartRateVariability.last?.interval == DateInterval(start: midnight, end: now))
        #expect(sut.nights.isEmpty)
    }

    // The span starts at 2:00 AM on the 14th, in a night from 11:00 PM: the night is whole, and drawn from
    // the span's start. The night before it ended before the span, so it is told and never drawn.
    @Test func aNightAcrossTheSpansStartIsWholeAndDrawnInsideIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let start = midnight.addingTimeInterval(-22 * 3_600)
        let span = DateInterval(start: start, end: midnight.addingTimeInterval(15 * 3_600))
        func asleep(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(from * 3_600), end: midnight.addingTimeInterval(to * 3_600), value: 1)
        }
        let samples = HealthSamples([
            .sleep: [asleep(-73, -65), asleep(-49, -41), asleep(-25, -17)],
            .heartRateVariability: [asleep(-23, -22), asleep(-30, -29)]
        ])

        let sut = HealthTimeline(samples, over: span, calendar: calendar)

        #expect(sut.nights.map(\.value) == [8, 8])
        #expect(sut.nights.map(\.drawn) == [nil, DateInterval(start: start, end: midnight.addingTimeInterval(-17 * 3_600))])
        #expect(sut.heartRateVariability.map(\.drawn) == [nil, DateInterval(start: start, end: midnight)])
        #expect(sut.night(at: start.addingTimeInterval(-4 * 3_600))?.interval.end == midnight.addingTimeInterval(-41 * 3_600))
    }

    // A night over at the very moment the span starts leaves nothing to draw, not a bar of no width.
    @Test func aNightThatEndsAsTheSpanStartsIsNotDrawn() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let night = HealthSample(start: midnight.addingTimeInterval(-7 * 3_600), end: midnight, value: 1)

        let sut = HealthTimeline(HealthSamples([.sleep: [night]]), over: DateInterval(start: midnight, duration: 3_600), calendar: calendar)

        #expect(sut.nights.map(\.drawn) == [nil])
        #expect(sut.night(at: midnight)?.value == 7)
    }

    // From 30 days before the day before the span's first one, which the first night's usual reads, and a day
    // before that, so a night that ended early in it is whole; by the week, the same before the week.
    @Test func theSamplesAreReadFromEarlyEnoughForWholeFirstDays() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        calendar.firstWeekday = 1
        let now = midnight.addingTimeInterval(15 * 3_600)
        let week = DateInterval(start: now.addingTimeInterval(-7 * 86_400), end: now)
        let hundredDays = DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)

        let actualWeek = HealthTimeline.readingInterval(for: week, calendar: calendar)
        let actualHundredDays = HealthTimeline.readingInterval(for: hundredDays, calendar: calendar)

        #expect(actualWeek == DateInterval(start: midnight.addingTimeInterval(-39 * 86_400), end: now))
        // 100 days before is Sunday, September 6.
        #expect(actualHundredDays == DateInterval(start: midnight.addingTimeInterval(-131 * 86_400), end: now))
    }

    // Asleep from 11 PM to 7 AM on the clock in New York: 7 hours the night the clocks go forward, 9 the
    // night they go back, and those days are 23 and 25 hours long.
    @Test(arguments: [(2026, 3, 8, 7.0, 23.0), (2026, 11, 1, 9.0, 25.0)])
    func aNightAcrossAClockChangeCountsTheHoursThatPassed(year: Int, month: Int, day: Int, expectedHours: Double, expectedDay: Double) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let start = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day - 1, hour: 23)))
        let end = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 7)))
        let now = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day + 2)))
        let samples = HealthSamples([
            .sleep: [HealthSample(start: start, end: end, value: 1)],
            .heartRateVariability: [HealthSample(start: end, end: end, value: 40)]
        ])

        let sut = HealthTimeline(samples, over: DateInterval(start: start.addingTimeInterval(-86_400), end: now), calendar: calendar)

        #expect(sut.nights.map(\.value) == [expectedHours])
        #expect(sut.heartRateVariability.map(\.interval.duration) == [expectedDay * 3_600])
    }

    // Ninety-two days are drawn by the day; a second more by the week.
    @Test func pastNinetyTwoDaysAMarkStandsForAWeek() throws {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let days = DateInterval(start: now.addingTimeInterval(-92 * 86_400), end: now)
        let longer = DateInterval(start: now.addingTimeInterval(-92 * 86_400 - 1), end: now)

        #expect(HealthTimeline(HealthSamples(), over: days, calendar: calendar).grain == .day)
        #expect(HealthTimeline(HealthSamples(), over: longer, calendar: calendar).grain == .week)
    }

    // The week of Sunday, December 6: nights of 6 and 8 hours on two days, 7 on average, and nothing on
    // the others, which don't count as zero. This week, from the 13th up to now: one of 5. The span
    // starts on a Sunday less a day, whose week is read whole and drawn from the span's start.
    @Test func aWeeksMarkIsTheMeanOfItsRecordedNightsAndDays() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        calendar.firstWeekday = 1
        let now = midnight.addingTimeInterval(15 * 3_600)
        // Saturday, September 5.
        let start = midnight.addingTimeInterval(-101 * 86_400)
        func asleep(day: Double, hours: Double) -> HealthSample {
            let start = midnight.addingTimeInterval(day * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval(hours * 3_600), value: hours * 10)
        }
        let recorded = [
            asleep(day: -1, hours: 5), asleep(day: -8, hours: 6), asleep(day: -5, hours: 8), asleep(day: -105, hours: 4), asleep(day: -108, hours: 9)
        ]
        let samples = HealthSamples([.sleep: recorded, .heartRateVariability: recorded])
        let weeks = [-107.0, -9, -2].map { DateInterval(start: midnight.addingTimeInterval($0 * 86_400), duration: 7 * 86_400) }

        let sut = HealthTimeline(samples, over: DateInterval(start: start, end: now), calendar: calendar)

        #expect(sut.nights.map(\.days) == weeks)
        #expect(sut.nights.map(\.value) == [4, 7, 5])
        #expect(sut.heartRateVariability.map(\.value) == [40, 70, 50])
        #expect(sut.nights.map(\.drawn) == [DateInterval(start: start, end: weeks[0].end), weeks[1], DateInterval(start: weeks[2].start, end: now)])
        #expect(sut.night(at: weeks[1].start)?.value == 7)
        #expect(sut.night(at: weeks[1].end.addingTimeInterval(-1))?.value == 7)
        #expect(sut.night(at: weeks[1].start.addingTimeInterval(-1)) == nil)
        #expect(sut.night(at: weeks[1].end)?.value == 5)
        #expect(sut.heartRateVariability(at: weeks[1].start)?.value == 70)
    }

    // The night of 11:00 PM to 7:00 AM: told from its start, through it, and for 24 hours after it.
    @Test(arguments: [(-3_601.0, false), (-3_600, true), (0, true), (25_200, true), (111_600, true), (111_601, false)])
    func aMomentIsToldTheNightHoldingItOrTheLastToEndInTheDayBefore(secondsFromMidnight: Double, isTold: Bool) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-3 * 86_400), end: midnight.addingTimeInterval(2 * 86_400))
        let night = HealthSample(start: midnight.addingTimeInterval(-3_600), end: midnight.addingTimeInterval(7 * 3_600), value: 1)

        let sut = HealthTimeline(HealthSamples([.sleep: [night]]), over: span, calendar: calendar)

        #expect((sut.night(at: midnight.addingTimeInterval(secondsFromMidnight)) != nil) == isTold)
    }

    @Test(arguments: [(-1.0, false), (0, true), (86_399, true), (86_400, false)])
    func aMomentIsToldItsOwnDaysHeartRateVariability(secondsFromMidnight: Double, isTold: Bool) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-3 * 86_400), end: midnight.addingTimeInterval(2 * 86_400))
        let sample = HealthSample(start: midnight.addingTimeInterval(3_600), end: midnight.addingTimeInterval(7_200), value: 44)

        let sut = HealthTimeline(HealthSamples([.heartRateVariability: [sample]]), over: span, calendar: calendar)

        #expect((sut.heartRateVariability(at: midnight.addingTimeInterval(secondsFromMidnight))?.value == 44) == isTold)
    }
}
