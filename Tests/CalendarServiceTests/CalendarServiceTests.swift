import Afluent
@testable import CalendarService
import DependencyInjection
import Foundation
import Mockable
import Testing

// The real service through its factory, over a mocked calendar.
@Suite("CalendarService", .timeLimit(.minutes(1)))
struct CalendarServiceTests {
    @Test("The service gives the store's access as it is", arguments: [CalendarAccess.notDetermined, .allowed, .refused, .restricted])
    func accessIsTheStores(access: CalendarAccess) {
        withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockCalendarEventStore()
            given(store).access.willReturn(access)
            Container.calendarEventStore.register { store }
            let expected = access
            let sut = Container.calendarService()

            let actual = sut.access

            #expect(actual == expected)
        }
    }

    @Test("Asking for the calendar gives the access once the person answered")
    func askingGivesTheAnswer() async throws {
        try await withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockCalendarEventStore()
            given(store).requestAccess().willReturn()
            given(store).access.willReturn(.allowed)
            Container.calendarEventStore.register { store }
            let expected = CalendarAccess.allowed
            let sut = Container.calendarService()

            let actual = try await sut.requestAccess().execute()

            #expect(actual == expected)
            verify(store).requestAccess().called(.once)
        }
    }

    @Test("A refusal gives refused")
    func aRefusalGivesRefused() async throws {
        try await withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockCalendarEventStore()
            given(store).requestAccess().willReturn()
            given(store).access.willReturn(.refused)
            Container.calendarEventStore.register { store }
            let expected = CalendarAccess.refused
            let sut = Container.calendarService()

            let actual = try await sut.requestAccess().execute()

            #expect(actual == expected)
        }
    }

    @Test("A failure to ask gives the access as it was")
    func aFailureToAskGivesTheAccessAsItWas() async throws {
        struct CannotAsk: Error {}
        try await withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockCalendarEventStore()
            given(store).requestAccess().willThrow(CannotAsk())
            given(store).access.willReturn(.notDetermined)
            Container.calendarEventStore.register { store }
            let expected = CalendarAccess.notDetermined
            let sut = Container.calendarService()

            let actual = try await sut.requestAccess().execute()

            #expect(actual == expected)
        }
    }

    @Test("Asking runs only when the work is executed")
    func askingWaitsForExecute() {
        withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockCalendarEventStore()
            given(store).requestAccess().willReturn()
            given(store).access.willReturn(.allowed)
            Container.calendarEventStore.register { store }
            let sut = Container.calendarService()

            _ = sut.requestAccess()

            verify(store).requestAccess().called(.never)
        }
    }

    @Test("With access, the load is each whole day's, read from the start of the first day to the end of the last")
    func withAccessTheLoadIsReadForWholeDays() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let third = try #require(calendar.date(byAdding: .day, value: 2, to: day))
        let events = [
            CalendarEvent(start: day.addingTimeInterval(9 * 3_600), end: day.addingTimeInterval(11 * 3_600), isAllDay: false),
            CalendarEvent(start: day.addingTimeInterval(24 * 3_600), end: third.addingTimeInterval(-1), isAllDay: true)
        ]
        try await withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockCalendarEventStore()
            given(store).access.willReturn(.allowed)
            given(store).events(in: .any).willReturn(events)
            Container.calendarEventStore.register { store }
            let expected = CalendarLoad(days: [
                CalendarDay(year: 2026, month: 12, day: 14): CalendarDayLoad(bookedHours: 2, timedEvents: 1, allDayEvents: 0),
                CalendarDay(year: 2026, month: 12, day: 15): CalendarDayLoad(bookedHours: 0, timedEvents: 0, allDayEvents: 1)
            ])
            let sut = Container.calendarService()

            // From 15:00 on the first day to 08:00 on the second.
            let actual = try await sut.load(
                in: DateInterval(start: day.addingTimeInterval(15 * 3_600), end: day.addingTimeInterval(32 * 3_600)),
                calendar: calendar
            ).execute()

            #expect(actual == expected)
            verify(store).events(in: .value(DateInterval(start: day, end: third))).called(.once)
        }
    }

    @Test("An interval ending at midnight reads no day after it")
    func anIntervalEndingAtMidnightReadsNoDayAfterIt() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: day))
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
            let expected = CalendarLoad(days: [CalendarDay(year: 2026, month: 12, day: 14): .free])
            let sut = Container.calendarService()

            let actual = try await sut.load(in: DateInterval(start: day.addingTimeInterval(9 * 3_600), end: next), calendar: calendar).execute()

            #expect(actual == expected)
            verify(store).events(in: .value(DateInterval(start: day, end: next))).called(.once)
        }
    }

    @Test("Without access there is no load, and the calendar isn't read", arguments: [CalendarAccess.notDetermined, .refused, .restricted])
    func withoutAccessThereIsNoLoad(access: CalendarAccess) async throws {
        try await withTestContainer {
            Container.calendarService.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockCalendarEventStore()
            given(store).access.willReturn(access)
            given(store).events(in: .any).willReturn([])
            Container.calendarEventStore.register { store }
            let sut = Container.calendarService()

            let actual = try await sut.load(
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), duration: 86_400),
                calendar: .current
            ).execute()

            #expect(actual == nil)
            verify(store).events(in: .any).called(.never)
        }
    }

    // Cancelled while the calendar is read: the stub, which runs in the reading task, cancels it,
    // and the load read is dropped rather than given.
    @Test("A load cancelled while the calendar is read throws CancellationError")
    func aLoadCancelledWhileReadingThrowsCancellation() async throws {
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
            let work = sut.load(in: DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), duration: 86_400), calendar: .current)

            await #expect(throws: CancellationError.self) {
                try await work.execute()
            }
            verify(store).events(in: .any).called(.once)
        }
    }

    @Test("A cancelled load throws CancellationError")
    func aCancelledLoadThrowsCancellation() async {
        await withTestContainer {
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
            let sut = Container.calendarService()
            let work = sut.load(in: DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), duration: 86_400), calendar: .current)

            work.cancel()

            await #expect(throws: CancellationError.self) {
                try await work.execute()
            }
        }
    }
}
