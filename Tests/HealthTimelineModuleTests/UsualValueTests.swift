import Foundation
import HealthService
import Testing
@testable import HealthTimelineModule

// What was usual before each night and day, worked by hand. Now is Tuesday, December 15, 2026, 3:00 PM UTC,
// days count back from that one, and a night of so many hours starts at midnight. See
// HealthTimelineAgreementTests for the predictions' rule and HealthTimelinePropertyTests for the reference.
@Suite
struct UsualValueTests {
    // Nights of 5, 6, 7, 7.5, 8, 9 and 10 hours before one of 4: the middle one. With an eighth of 6.5, halfway
    // between the middle two.
    @Test(arguments: [([5.0, 9, 7, 10, 7.5, 6, 8], 7.5), ([5, 9, 7, 10, 7.5, 6, 8, 6.5], 7.25)])
    func theUsualIsTheMedianOfTheDaysBefore(before: [Double], expected: Double) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight, end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = ([4] + before).enumerated().map { day, hours in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval(hours * 3_600), value: hours * 10)
        }

        let sut = HealthTimeline(HealthSamples([.sleep: recorded, .heartRateVariability: recorded]), over: span, calendar: calendar)

        #expect(sut.nights.last?.value == 4)
        #expect(sut.nights.last?.usual == expected)
        #expect(sut.heartRateVariability.last?.usual == expected * 10)
    }

    // Six days before, however long ago the rest were, give none; a seventh does.
    @Test(arguments: [(6, nil), (7, 8.0)] as [(Int, Double?)])
    func fewerThanSevenDaysGiveNoUsual(count: Int, expected: Double?) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight, end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = (0 ... count).map { day in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval((day == 0 ? 2 : 8) * 3_600), value: 1)
        }

        let sut = HealthTimeline(HealthSamples([.sleep: recorded]), over: span, calendar: calendar)

        #expect(sut.nights.last?.usual == expected)
        #expect(sut.nights.last?.isWellBelowUsual == (expected != nil))
    }

    // Seven nights whose first is 30 days before the last count, 31 days before don't.
    @Test(arguments: [(30, true), (31, false)]) func onlyThe30DaysBeforeCount(earliest: Int, isUsual: Bool) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight, end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = ([0, earliest] + Array(1 ... 6)).map { day in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval(7 * 3_600), value: 1)
        }

        let sut = HealthTimeline(HealthSamples([.sleep: recorded]), over: span, calendar: calendar)

        #expect((sut.nights.last?.usual != nil) == isUsual)
    }

    // The clocks go forward in New York on March 8, 2026: 30 days before March 20 is February 18 at midnight, which is
    // 30 days less an hour before it.
    @Test func theDaysBeforeAreTheCalendarsAcrossAClockChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let last = try #require(calendar.date(from: DateComponents(year: 2_026, month: 3, day: 20)))
        let recorded = try ([0, 30] + Array(1 ... 6)).map { day in
            let start = try #require(calendar.date(byAdding: .day, value: -day, to: last))
            return HealthSample(start: start, end: start, value: 50)
        }

        let sut = HealthTimeline(
            HealthSamples([.heartRateVariability: recorded]), over: DateInterval(start: last, duration: 3_600), calendar: calendar
        )

        #expect(sut.heartRateVariability.last?.usual == 50)
    }

    // 80% of a usual 50 is 40: at it and under it is well below, over it isn't.
    @Test(arguments: [(40.0, true), (39.9, true), (40.1, false), (50, false), (70, false)])
    func aFifthUnderTheUsualIsWellBelowIt(value: Double, isWellBelow: Bool) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight, end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = (0 ... 7).map { day in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start, value: day == 0 ? value : 50)
        }

        let sut = HealthTimeline(HealthSamples([.heartRateVariability: recorded]), over: span, calendar: calendar)

        #expect(sut.heartRateVariability.last?.isWellBelowUsual == isWellBelow)
    }

    // By the week over a hundred days: 8 hours a night until this week, which began on Sunday the 13th, and
    // then 5, 4 and 3. Its mean of 4 is compared with the nights before the 13th alone.
    @Test func aWeeksUsualIsThatOfTheDaysBeforeItsFirst() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        calendar.firstWeekday = 1
        let now = midnight.addingTimeInterval(15 * 3_600)
        let recorded = [(0, 3.0), (1, 4), (2, 5)] + (3 ... 9).map { ($0, 8) }
        let nights = recorded.map { day, hours in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval(hours * 3_600), value: 1)
        }

        let sut = HealthTimeline(
            HealthSamples([.sleep: nights]), over: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now), calendar: calendar
        )

        #expect(sut.grain == .week)
        #expect(sut.nights.map(\.value) == [8, 4])
        #expect(sut.nights.map(\.usual) == [nil, 8])
        #expect(sut.nights.map(\.isWellBelowUsual) == [false, true])
    }

    // What is read before the span gives the first day of it its usual, and no mark of its own.
    @Test func theDaysReadForTheUsualHaveNoMark() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_292_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight, end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = (0 ... 31).map { day in
            let start = midnight.addingTimeInterval(Double(-day) * 86_400)
            return HealthSample(start: start, end: start, value: Double(day))
        }

        let sut = HealthTimeline(HealthSamples([.heartRateVariability: recorded]), over: span, calendar: calendar)

        // The day before the span too, which a moment early in it can be told.
        #expect(sut.heartRateVariability.map(\.value) == [1, 0])
        #expect(sut.heartRateVariability.map(\.usual) == [16.5, 15.5])
    }
}
