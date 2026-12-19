// Property tests against a naive reference: for any events over a span of days, each day's booked
// hours are what a sweep over every boundary finds covered, and its counts those of the events that
// touch it. Each test is self-contained; see CalendarLoadTests.swift for the hand-worked cases.

import CalendarService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

@Suite("CalendarLoad: properties")
struct CalendarLoadPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("Each day's load is the reference sweep's", .tags(.randomized))
    func eachDaysLoadMatchesTheReference() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        // Across the spring daylight saving change, so one day is 23 hours long.
        let first = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 6)))
        let dayStarts = try (0 ... 5).map { try #require(calendar.date(byAdding: .day, value: $0, to: first)) }
        let span = DateInterval(start: dayStarts[0], end: dayStarts[5])
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 20)
            let events: [CalendarEvent] = (0 ..< count).map { _ in
                // From a day before the span to a day after it, to the minute, some of no length.
                let start = span.start.addingTimeInterval(TimeInterval(generator.integer(in: -1_440 ... 8_640) * 60))
                let length = TimeInterval(generator.integer(in: 0 ... 2_000) * 60)
                return CalendarEvent(start: start, end: start.addingTimeInterval(length), isAllDay: generator.bernoulli(0.2))
            }
            let expected = Dictionary(uniqueKeysWithValues: (0 ..< 5).map { index in
                Self.reference(events, dayStart: dayStarts[index], dayEnd: dayStarts[index + 1], calendar: calendar)
            })

            let actual = CalendarLoad(events: events, covering: span, calendar: calendar)

            #expect(actual.days.keys.sorted() == expected.keys.sorted())
            for day in expected.keys.sorted() {
                let actualLoad = try #require(actual[day])
                let expectedLoad = try #require(expected[day])
                #expect(abs(actualLoad.bookedHours - expectedLoad.bookedHours) < 1e-9)
                #expect(actualLoad.timedEvents == expectedLoad.timedEvents)
                #expect(actualLoad.allDayEvents == expectedLoad.allDayEvents)
            }
        }
    }

    // A sweep: every event boundary within the day cuts it into pieces, and a piece is booked when
    // a timed event covers its middle.
    private static func reference(_ events: [CalendarEvent], dayStart: Date, dayEnd: Date, calendar: Calendar) -> (CalendarDay, CalendarDayLoad) {
        func touches(_ event: CalendarEvent) -> Bool {
            event.end > event.start ? event.start < dayEnd && event.end > dayStart : event.start >= dayStart && event.start < dayEnd
        }
        let timed = events.filter { !$0.isAllDay && touches($0) }
        let cuts = Set([dayStart, dayEnd] + timed.flatMap { [$0.start, $0.end] }.filter { $0 > dayStart && $0 < dayEnd }).sorted()
        var booked: TimeInterval = 0
        for (from, to) in zip(cuts, cuts.dropFirst()) {
            let middle = from.addingTimeInterval(to.timeIntervalSince(from) / 2)
            if timed.contains(where: { $0.start <= middle && middle < $0.end }) {
                booked += to.timeIntervalSince(from)
            }
        }
        let load = CalendarDayLoad(
            bookedHours: booked / 3_600,
            timedEvents: timed.count,
            allDayEvents: events.filter { $0.isAllDay && touches($0) }.count
        )
        return (CalendarDay(dayStart, in: calendar), load)
    }
}
