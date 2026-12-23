import Afluent
@testable import CalendarService
import DependencyInjection
import Foundation
import Generators
import MigraineTrackerTestSupport
import Mockable
import PropertyBased
import Sampling
import Testing

// The real service through its factory, over a mocked calendar that, as EventKit does, gives every
// event touching the span asked for, so an event across a month's edge comes back in both months.
@Suite("CalendarService: a month at a time", .timeLimit(.minutes(1)))
struct CalendarServiceMonthsTests {
    @Test("A long span is read a month at a time, and an event across a month's edge counts once on each day it touches")
    func anEventAcrossAMonthsEdgeCountsOnceADay() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let first = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let edge = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 14)))
        let end = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 21)))
        // 22:00 on January 13th to 03:00 on the 14th, and all of the 13th and 14th.
        let timed = CalendarEvent(start: edge.addingTimeInterval(-2 * 3_600), end: edge.addingTimeInterval(3 * 3_600), isAllDay: false)
        let allDay = CalendarEvent(start: edge.addingTimeInterval(-24 * 3_600), end: edge.addingTimeInterval(24 * 3_600), isAllDay: true)
        try await withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockCalendarEventStore()
            given(store).access.willReturn(.allowed)
            given(store).events(in: .any).willProduce { interval in
                [timed, allDay].filter { $0.start < interval.end && $0.end > interval.start }
            }
            Container.calendarEventStore.register { store }
            let expectedThirteenth = CalendarDayLoad(bookedHours: 2, timedEvents: 1, allDayEvents: 1)
            let expectedFourteenth = CalendarDayLoad(bookedHours: 3, timedEvents: 1, allDayEvents: 1)
            let expectedDays = 38
            let sut = Container.calendarService()

            let actual = try #require(try await sut.load(in: DateInterval(start: first, end: end), calendar: calendar).execute())

            #expect(actual[CalendarDay(year: 2027, month: 1, day: 13)] == expectedThirteenth)
            #expect(actual[CalendarDay(year: 2027, month: 1, day: 14)] == expectedFourteenth)
            #expect(actual.days.count == expectedDays)
            verify(store).events(in: .value(DateInterval(start: first, end: edge))).called(.once)
            verify(store).events(in: .value(DateInterval(start: edge, end: end))).called(.once)
            verify(store).events(in: .any).called(2)
        }
    }

    @Test("A span of exactly a month is read in one call")
    func aMonthIsOneRead() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let first = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let end = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 14)))
        try await withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockCalendarEventStore()
            given(store).access.willReturn(.allowed)
            given(store).events(in: .any).willReturn([])
            Container.calendarEventStore.register { store }
            let expectedDays = 31
            let sut = Container.calendarService()

            let actual = try #require(try await sut.load(in: DateInterval(start: first, end: end), calendar: calendar).execute())

            #expect(actual.days.count == expectedDays)
            verify(store).events(in: .value(DateInterval(start: first, end: end))).called(.once)
            verify(store).events(in: .any).called(.once)
        }
    }

    // The stub, which runs in the reading task, cancels it during the first month's read: the next
    // month is never read, and the load is dropped.
    @Test("A load cancelled during one month's read reads no further month")
    func aCancelledLoadReadsNoFurtherMonth() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let first = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let end = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 1)))
        await withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockCalendarEventStore()
            given(store).access.willReturn(.allowed)
            given(store).events(in: .any).willProduce { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return []
            }
            Container.calendarEventStore.register { store }
            let sut = Container.calendarService()
            let work = sut.load(in: DateInterval(start: first, end: end), calendar: calendar)

            await #expect(throws: CancellationError.self) {
                try await work.execute()
            }
            verify(store).events(in: .any).called(.once)
        }
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("Read a month at a time, each day's load is the one the whole span's events give", .tags(.randomized))
    func monthsGiveTheWholeSpansLoad() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        // Across both daylight saving changes, so months start on days 23 and 25 hours long.
        let first = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 20)))
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 50, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let days = generator.integer(in: 1 ... 330)
            let end = calendar.date(byAdding: .day, value: days, to: first) ?? first
            let count = generator.integer(in: 0 ... 30)
            let events: [CalendarEvent] = (0 ..< count).map { _ in
                // Anywhere in the span, to the minute, up to three days long, some of no length.
                let start = first.addingTimeInterval(TimeInterval(generator.integer(in: -1_440 ... days * 1_440) * 60))
                let length = TimeInterval(generator.integer(in: 0 ... 4_320) * 60)
                return CalendarEvent(start: start, end: start.addingTimeInterval(length), isAllDay: generator.bernoulli(0.2))
            }
            let span = DateInterval(start: first, end: end)
            let expected = CalendarLoad(events: events, covering: span, calendar: calendar)

            let actual = try? await withTestContainer {
                Container.calendarService.useProduction()
                Container.calendarUsePreference.register {
                    let on = MockCalendarUsePreference()
                    given(on).isOn.willReturn(true)
                    return on
                }
                let store = MockCalendarEventStore()
                given(store).access.willReturn(.allowed)
                given(store).events(in: .any).willProduce { interval in
                    events.filter { event in
                        event.end > event.start
                            ? event.start < interval.end && event.end > interval.start
                            : event.start >= interval.start && event.start < interval.end
                    }
                }
                Container.calendarEventStore.register { store }
                return try await Container.calendarService().load(in: span, calendar: calendar).execute()
            }

            #expect(actual?.days.keys.sorted() == expected.days.keys.sorted())
            for day in expected.days.keys.sorted() {
                let actualLoad = actual?[day]
                let expectedLoad = expected[day]
                #expect(abs((actualLoad?.bookedHours ?? -1) - (expectedLoad?.bookedHours ?? 0)) < 1e-9)
                #expect(actualLoad?.timedEvents == expectedLoad?.timedEvents)
                #expect(actualLoad?.allDayEvents == expectedLoad?.allDayEvents)
            }
        }
    }
}
