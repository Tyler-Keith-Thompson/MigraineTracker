import CalendarService
import Foundation
import Testing

// Each test builds its own calendar in New York's time zone, so the days are the same on every
// machine.
@Suite("CalendarLoad")
struct CalendarLoadTests {
    @Test("Two overlapping events book the hours they share once")
    func overlappingEventsBookTheirUnion() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: day))
        // 9:00 to 11:00 and 10:00 to 12:30: three and a half hours, not four and a half.
        let events = [
            CalendarEvent(start: day.addingTimeInterval(9 * 3_600), end: day.addingTimeInterval(11 * 3_600), isAllDay: false),
            CalendarEvent(start: day.addingTimeInterval(10 * 3_600), end: day.addingTimeInterval(12.5 * 3_600), isAllDay: false)
        ]
        let expected = CalendarDayLoad(bookedHours: 3.5, timedEvents: 2, allDayEvents: 0)

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: next), calendar: calendar)

        let actual = sut[CalendarDay(year: 2026, month: 12, day: 14)]
        #expect(actual == expected)
    }

    @Test("An event inside another books only the outer one's hours")
    func anEventInsideAnotherAddsNothing() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: day))
        let events = [
            CalendarEvent(start: day.addingTimeInterval(8 * 3_600), end: day.addingTimeInterval(17 * 3_600), isAllDay: false),
            CalendarEvent(start: day.addingTimeInterval(9 * 3_600), end: day.addingTimeInterval(10 * 3_600), isAllDay: false),
            CalendarEvent(start: day.addingTimeInterval(19 * 3_600), end: day.addingTimeInterval(20 * 3_600), isAllDay: false)
        ]
        let expected = CalendarDayLoad(bookedHours: 10, timedEvents: 3, allDayEvents: 0)

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: next), calendar: calendar)

        let actual = sut[CalendarDay(year: 2026, month: 12, day: 14)]
        #expect(actual == expected)
    }

    @Test("Events that only touch book both their hours")
    func eventsThatTouchBookBoth() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: day))
        let events = [
            CalendarEvent(start: day.addingTimeInterval(9 * 3_600), end: day.addingTimeInterval(10 * 3_600), isAllDay: false),
            CalendarEvent(start: day.addingTimeInterval(10 * 3_600), end: day.addingTimeInterval(11 * 3_600), isAllDay: false)
        ]
        let expected = CalendarDayLoad(bookedHours: 2, timedEvents: 2, allDayEvents: 0)

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: next), calendar: calendar)

        let actual = sut[CalendarDay(year: 2026, month: 12, day: 14)]
        #expect(actual == expected)
    }

    @Test("An all-day event is counted apart and books no hours")
    func allDayEventsAreCountedApart() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: day))
        // As EventKit gives one: from midnight to the last second of the day.
        let events = [
            CalendarEvent(start: day, end: next.addingTimeInterval(-1), isAllDay: true),
            CalendarEvent(start: day.addingTimeInterval(9 * 3_600), end: day.addingTimeInterval(10 * 3_600), isAllDay: false)
        ]
        let expected = CalendarDayLoad(bookedHours: 1, timedEvents: 1, allDayEvents: 1)

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: next), calendar: calendar)

        let actual = sut[CalendarDay(year: 2026, month: 12, day: 14)]
        #expect(actual == expected)
    }

    @Test("An all-day event of two days counts on each")
    func aTwoDayAllDayEventCountsOnEachDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let third = try #require(calendar.date(byAdding: .day, value: 2, to: day))
        let fourth = try #require(calendar.date(byAdding: .day, value: 3, to: day))
        let events = [CalendarEvent(start: day, end: third.addingTimeInterval(-1), isAllDay: true)]
        let expected = [
            CalendarDayLoad(bookedHours: 0, timedEvents: 0, allDayEvents: 1),
            CalendarDayLoad(bookedHours: 0, timedEvents: 0, allDayEvents: 1),
            CalendarDayLoad.free
        ]

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: fourth), calendar: calendar)

        let actual = [14, 15, 16].map { sut[CalendarDay(year: 2026, month: 12, day: $0)] }
        #expect(actual == expected)
    }

    @Test("An event past midnight books its hours on each day it touches")
    func anEventPastMidnightIsSplitAtIt() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let third = try #require(calendar.date(byAdding: .day, value: 2, to: day))
        // 22:00 to 01:00 the next day.
        let events = [CalendarEvent(start: day.addingTimeInterval(22 * 3_600), end: day.addingTimeInterval(25 * 3_600), isAllDay: false)]
        let expected = [
            CalendarDayLoad(bookedHours: 2, timedEvents: 1, allDayEvents: 0),
            CalendarDayLoad(bookedHours: 1, timedEvents: 1, allDayEvents: 0)
        ]

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: third), calendar: calendar)

        let actual = [14, 15].map { sut[CalendarDay(year: 2026, month: 12, day: $0)] }
        #expect(actual == expected)
    }

    @Test("An event ending at midnight books nothing on the next day")
    func anEventEndingAtMidnightStaysOnItsDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: day))
        let third = try #require(calendar.date(byAdding: .day, value: 2, to: day))
        let events = [CalendarEvent(start: day.addingTimeInterval(23 * 3_600), end: next, isAllDay: false)]
        let expected = [CalendarDayLoad(bookedHours: 1, timedEvents: 1, allDayEvents: 0), CalendarDayLoad.free]

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: third), calendar: calendar)

        let actual = [14, 15].map { sut[CalendarDay(year: 2026, month: 12, day: $0)] }
        #expect(actual == expected)
    }

    @Test("An event of no length counts on the day it starts in and books nothing")
    func anEventOfNoLengthCountsOnce() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: day))
        let third = try #require(calendar.date(byAdding: .day, value: 2, to: day))
        // One at midnight, the second day's first moment, and one whose end comes before its start.
        let events = [
            CalendarEvent(start: next, end: next, isAllDay: false),
            CalendarEvent(start: day.addingTimeInterval(9 * 3_600), end: day.addingTimeInterval(8 * 3_600), isAllDay: false)
        ]
        let expected = [
            CalendarDayLoad(bookedHours: 0, timedEvents: 1, allDayEvents: 0),
            CalendarDayLoad(bookedHours: 0, timedEvents: 1, allDayEvents: 0)
        ]

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: third), calendar: calendar)

        let actual = [14, 15].map { sut[CalendarDay(year: 2026, month: 12, day: $0)] }
        #expect(actual == expected)
    }

    @Test("No events give a free day for each day of the span, and no day outside it")
    func noEventsGiveFreeDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let third = try #require(calendar.date(byAdding: .day, value: 2, to: day))
        let expected: [CalendarDay: CalendarDayLoad] = [
            CalendarDay(year: 2026, month: 12, day: 14): .free,
            CalendarDay(year: 2026, month: 12, day: 15): .free
        ]

        let sut = CalendarLoad(events: [], covering: DateInterval(start: day, end: third), calendar: calendar)

        let actual = sut.days
        #expect(actual == expected)
        #expect(sut[CalendarDay(year: 2026, month: 12, day: 16)] == nil)
        #expect(sut[CalendarDay(year: 2026, month: 12, day: 13)] == nil)
    }

    @Test("A span of no length covers the day it starts in")
    func aSpanOfNoLengthCoversItsDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let moment = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 15)))
        let expected: [CalendarDay: CalendarDayLoad] = [CalendarDay(year: 2026, month: 12, day: 14): .free]

        let sut = CalendarLoad(events: [], covering: DateInterval(start: moment, duration: 0), calendar: calendar)

        let actual = sut.days
        #expect(actual == expected)
    }

    @Test("A span of no length at midnight covers the day that midnight starts")
    func aSpanOfNoLengthAtMidnightCoversTheDayItStarts() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let expected: [CalendarDay: CalendarDayLoad] = [CalendarDay(year: 2026, month: 12, day: 14): .free]

        let sut = CalendarLoad(events: [], covering: DateInterval(start: midnight, duration: 0), calendar: calendar)

        let actual = sut.days
        #expect(actual == expected)
    }

    @Test("Events outside the span are left out")
    func eventsOutsideTheSpanAreLeftOut() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: day))
        let events = [
            CalendarEvent(start: day.addingTimeInterval(-3 * 3_600), end: day.addingTimeInterval(-3_600), isAllDay: false),
            CalendarEvent(start: next.addingTimeInterval(3_600), end: next.addingTimeInterval(2 * 3_600), isAllDay: false),
            CalendarEvent(start: next, end: next.addingTimeInterval(86_399), isAllDay: true),
            // Of no length, at the span's end and after it.
            CalendarEvent(start: next, end: next, isAllDay: false),
            CalendarEvent(start: next.addingTimeInterval(3_600), end: next.addingTimeInterval(3_600), isAllDay: false)
        ]
        let expected: [CalendarDay: CalendarDayLoad] = [CalendarDay(year: 2026, month: 12, day: 14): .free]

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: next), calendar: calendar)

        let actual = sut.days
        #expect(actual == expected)
    }

    @Test("A day that loses an hour to daylight saving can be booked for 23 hours at most")
    func theDaylightSavingDayIsTwentyThreeHoursLong() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        // New York springs forward on March 8, 2026.
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8)))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: day))
        let events = [CalendarEvent(start: day.addingTimeInterval(-3_600), end: next.addingTimeInterval(3_600), isAllDay: false)]
        let expected = CalendarDayLoad(bookedHours: 23, timedEvents: 1, allDayEvents: 0)

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: next), calendar: calendar)

        let actual = sut[CalendarDay(year: 2026, month: 3, day: 8)]
        #expect(actual == expected)
    }

    @Test("A day that gains an hour from daylight saving can be booked for 25 hours")
    func theDaylightSavingDayIsTwentyFiveHoursLong() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        // New York falls back on November 1, 2026.
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: day))
        let events = [CalendarEvent(start: day, end: next, isAllDay: false)]
        let expected = CalendarDayLoad(bookedHours: 25, timedEvents: 1, allDayEvents: 0)

        let sut = CalendarLoad(events: events, covering: DateInterval(start: day, end: next), calendar: calendar)

        let actual = sut[CalendarDay(year: 2026, month: 11, day: 1)]
        #expect(actual == expected)
    }

    @Test("A day is the date in the calendar's time zone")
    func aDayIsTheDateInTheCalendarsTimeZone() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        // 2026-12-14 20:00 in New York is 2026-12-15 10:00 in Tokyo.
        let moment = try #require(newYork.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 20)))
        let expected = [CalendarDay(year: 2026, month: 12, day: 14), CalendarDay(year: 2026, month: 12, day: 15)]

        let actual = [CalendarDay(moment, in: newYork), CalendarDay(moment, in: tokyo)]

        #expect(actual == expected)
    }

    @Test("Days order by year, then month, then day")
    func daysOrderByTheirDate() {
        let expected = [
            CalendarDay(year: 2025, month: 12, day: 31),
            CalendarDay(year: 2026, month: 1, day: 2),
            CalendarDay(year: 2026, month: 2, day: 1)
        ]

        let actual = [
            CalendarDay(year: 2026, month: 2, day: 1),
            CalendarDay(year: 2025, month: 12, day: 31),
            CalendarDay(year: 2026, month: 1, day: 2)
        ].sorted()

        #expect(actual == expected)
    }
}
