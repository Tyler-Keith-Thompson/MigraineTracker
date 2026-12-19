import Foundation

// A thin adapter over EKEventStore, on iOS alone, where the app asks for the calendar. The decisions
// (what is read, how a day's load is worked out) live in _CalendarService and CalendarLoad, where the
// Mac tests reach them; this file only translates EventKit's types.
#if canImport(EventKit) && os(iOS)
import EventKit

// Full access, the least that reads events: EventKit's only other grant, write-only access, adds
// events and can't read one (iOS 17). Rejected: the older requestAccess(to:), deprecated and the
// same full access under another name.
//
// A store made for each call and let go after it: EKEventStore isn't Sendable, and a fresh store
// sees an access granted since the last call. The calendar is read on every risk assessment (after
// each fill, for each risks() subscriber and in each background refresh), a month of it a call
// (_CalendarService splits the span), so a store is made a dozen or so times an assessment, which
// costs little beside the reads themselves. Rejected: one store kept in an actor, whose async
// request would have to send the actor's store across isolation, and `@preconcurrency import
// EventKit`, which only quiets the checker.
//
// events(matching:) blocks until EventKit has searched every calendar, so it runs on a queue of its
// own rather than on a thread of Swift's cooperative pool, which a blocked thread would starve
// (watchOS and a busy iPhone have only a few). Serial, so reads don't pile up threads.
struct _CalendarEventStore: CalendarEventStore {
    private static let reads = DispatchQueue(label: "CalendarService.events", qos: .utility)

    var access: CalendarAccess {
        CalendarAccess(EKEventStore.authorizationStatus(for: .event))
    }

    func requestAccess() async throws {
        _ = try await EKEventStore().requestFullAccessToEvents()
    }

    func events(in interval: DateInterval) async -> [CalendarEvent] {
        await withCheckedContinuation { continuation in
            Self.reads.async {
                let store = EKEventStore()
                let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
                // Only the times and the all-day flag are read from each event: never its title,
                // people, place, notes or calendar.
                continuation.resume(returning: store.events(matching: predicate).map { event in
                    CalendarEvent(start: event.startDate, end: event.endDate, isAllDay: event.isAllDay)
                })
            }
        }
    }
}

extension CalendarAccess {
    /// What EventKit's `status` lets the app do with events.
    package init(_ status: EKAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .fullAccess: self = .allowed
        case .restricted: self = .restricted
        case .denied, .writeOnly: self = .refused
        @unknown default: self = .refused
        }
    }
}
#else
// Where the app doesn't ask for the calendar (macOS, watchOS, Linux): nothing to read, and the
// person is never asked.
struct _CalendarEventStore: CalendarEventStore {
    var access: CalendarAccess { .refused }

    func requestAccess() async throws {}

    func events(in interval: DateInterval) async -> [CalendarEvent] {
        []
    }
}
#endif
