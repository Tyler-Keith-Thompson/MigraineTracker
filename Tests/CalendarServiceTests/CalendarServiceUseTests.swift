import Afluent
@testable import CalendarService
import DependencyInjection
import Foundation
import Mockable
import Testing

// The real service through its factory, over a mocked calendar, with the app's own switch: off, the
// service reads nothing whatever the system's access says. The switch is the real preference over a
// defaults suite of the test's own where the test turns it, removed when it ends.
@Suite(.timeLimit(.minutes(1)))
struct CalendarServiceUseTests {
    @Test func withTheCalendarTurnedOffALoadIsNoneAndTheCalendarIsAskedNothing() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = Date(timeIntervalSince1970: 1_797_379_200)
        try await withTestContainer {
            Container.calendarService.useProduction()
            let off = MockCalendarUsePreference()
            given(off).isOn.willReturn(false)
            Container.calendarUsePreference.register { off }
            let store = MockCalendarEventStore()
            given(store).access.willReturn(.allowed)
            given(store).events(in: .any).willReturn([])
            Container.calendarEventStore.register { store }
            let sut = Container.calendarService()

            let actual = try await sut.load(in: DateInterval(start: day, duration: 24 * 3_600), calendar: calendar).execute()

            #expect(actual == nil)
            verify(store).access.called(.never)
            verify(store).events(in: .any).called(.never)
        }
    }

    // The access is the system's still: the switch stops the reads, not what iOS says the app may do.
    @Test func withTheCalendarTurnedOffTheAccessIsTheStoresStill() {
        withTestContainer {
            Container.calendarService.useProduction()
            let off = MockCalendarUsePreference()
            given(off).isOn.willReturn(false)
            Container.calendarUsePreference.register { off }
            let store = MockCalendarEventStore()
            given(store).access.willReturn(.allowed)
            Container.calendarEventStore.register { store }
            let expected = CalendarAccess.allowed
            let sut = Container.calendarService()

            let actual = sut.access

            #expect(actual == expected)
        }
    }

    // The switch is read as the work runs: a load built before the person turned the calendar off
    // reads nothing once it runs.
    @Test func aLoadBuiltBeforeTheCalendarWasTurnedOffReadsNothing() async throws {
        let suiteName = "CalendarServiceUseTests.builtBefore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = Date(timeIntervalSince1970: 1_797_379_200)
        try await withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            let store = MockCalendarEventStore()
            given(store).access.willReturn(.allowed)
            given(store).events(in: .any).willReturn([])
            Container.calendarEventStore.register { store }
            let sut = Container.calendarService()
            let load = sut.load(in: DateInterval(start: day, duration: 24 * 3_600), calendar: calendar)
            Container.calendarUsePreference().turnOff()

            let actual = try await load.execute()

            #expect(actual == nil)
            verify(store).events(in: .any).called(.never)
        }
    }

    @Test func turnedBackOnTheCalendarIsReadAgain() async throws {
        let suiteName = "CalendarServiceUseTests.backOn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = Date(timeIntervalSince1970: 1_797_379_200)
        let next = day.addingTimeInterval(24 * 3_600)
        try await withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            let store = MockCalendarEventStore()
            given(store).access.willReturn(.allowed)
            let meeting = CalendarEvent(start: day.addingTimeInterval(9 * 3_600), end: day.addingTimeInterval(11 * 3_600), isAllDay: false)
            given(store).events(in: .any).willReturn([meeting])
            Container.calendarEventStore.register { store }
            let preference = Container.calendarUsePreference()
            let sut = Container.calendarService()
            let interval = DateInterval(start: day, end: next)
            preference.turnOff()
            let whileOff = try await sut.load(in: interval, calendar: calendar).execute()
            let expected = CalendarLoad(days: [
                CalendarDay(year: 2026, month: 12, day: 16): CalendarDayLoad(bookedHours: 2, timedEvents: 1, allDayEvents: 0)
            ])

            preference.turnOn()

            let actual = try await sut.load(in: interval, calendar: calendar).execute()
            #expect(whileOff == nil)
            #expect(actual == expected)
            verify(store).events(in: .value(interval)).called(.once)
        }
    }
}
