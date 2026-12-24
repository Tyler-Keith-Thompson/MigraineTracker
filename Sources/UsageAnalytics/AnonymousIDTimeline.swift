import Foundation

// A timeline rather than one identifier read as each batch is encoded: a record waiting in the
// store, or in a batch PostHog hasn't taken yet, is sent long after it was tracked, and must go
// under the identifier it was tracked under, not the one there is by then. Each record is looked up
// by its own timestamp, the time it was tracked, which the record store keeps with it. Rejected: an
// enricher stamping the identifier in each record's context, as Traffluent's stores keep none of an
// app's own context keys, so a record read back after a relaunch would come without it.
/// The anonymous identifiers the install's events have gone under, oldest first: each from its
/// start until the next one's, with spans while sharing was off between them.
struct AnonymousIDTimeline: Sendable, Equatable, Codable {
    /// The most periods kept; past it the oldest go, and a record tracked before what is kept
    /// belongs to none.
    static let capacity = 64

    /// The periods, oldest first, each starting later than the one before.
    private(set) var periods: [Period]

    /// A timeline with no period: nothing has been shared.
    init() {
        periods = []
    }

    /// One span of time and the identifier events tracked in it go under.
    struct Period: Sendable, Equatable, Codable {
        /// When it began.
        let start: Date
        /// The identifier events tracked in it go under, or nil while sharing was off.
        let id: UUID?
        /// When the identifier before this one, the last one events went under, stopped being used;
        /// nil when none came before. A session begun by then may have gone under it.
        let earlierIDEnded: Date?
    }

    /// The identifier events tracked now go under: nil while sharing is off, or before it was ever
    /// on.
    var current: UUID? {
        periods.last?.id
    }

    /// When the latest period began, which no later period may start before.
    var latestStart: Date? {
        periods.last?.start
    }

    /// The period a record tracked at `date` belongs to: the latest one begun at or before it.
    ///
    /// - Parameter date: When the record was tracked.
    /// - Returns: The period, or nil when `date` comes before every period kept.
    /// - Complexity: O(*n*) in the number of periods, at most ``capacity``.
    func period(at date: Date) -> Period? {
        periods.last { $0.start <= date }
    }

    /// The timeline with events tracked from `date` going under `id`, or under none for nil.
    ///
    /// Only a change starts a period: sharing off while it is off (or was never on), or the
    /// identifier already current, changes nothing. Past ``capacity`` the oldest periods go.
    ///
    /// - Parameters:
    ///   - id: The identifier from `date` on, or nil as sharing goes off.
    ///   - date: When it starts, no earlier than ``latestStart``.
    /// - Returns: The timeline with the period added.
    func starting(_ id: UUID?, at date: Date) -> AnonymousIDTimeline {
        guard id != current else { return self }
        var timeline = self
        timeline.periods.append(Period(start: date, id: id, earlierIDEnded: id == nil ? nil : lastIDEnd(before: date)))
        timeline.periods = Array(timeline.periods.suffix(Self.capacity))
        return timeline
    }

    // The latest period with an identifier ended where the period after it began, or at `date` when
    // it is the current one.
    /// When the last identifier events went under stopped being used, were a period to start at
    /// `date`.
    private func lastIDEnd(before date: Date) -> Date? {
        guard let index = periods.lastIndex(where: { $0.id != nil }) else { return nil }
        return periods.index(after: index) < periods.endIndex ? periods[periods.index(after: index)].start : date
    }
}

extension AnonymousIDTimeline.Period {
    // A session spanning a change of identifier would link the two: its events before went under
    // the earlier identifier with the same `$session_id`. A session's identifier is a version 7
    // UUID whose first 48 bits are its start in Unix milliseconds (Traffluent's `.sessions()`), so
    // its start is read from it. Within the millisecond the earlier identifier ended, which can't
    // be told apart, the session counts as begun by then. Rejected: the session sent under a
    // derived identifier, as a version 7 UUID's start would still match the earlier one's, and
    // anything else isn't a session PostHog reads.
    /// Whether an event of `session` tracked in this period may carry it: false when the session
    /// had begun by the time the identifier before this one stopped being used, or its start can't
    /// be read.
    ///
    /// - Parameter session: The session's identifier, a version 7 UUID.
    /// - Returns: Whether `$session_id` may go with the event.
    func carries(session: UUID) -> Bool {
        guard let earlierIDEnded else { return true }
        guard let started = session.version7Milliseconds else { return false }
        return Double(started) > (earlierIDEnded.timeIntervalSince1970 * 1_000).rounded(.down)
    }
}

extension UUID {
    /// The Unix milliseconds a version 7 UUID begins with (RFC 9562, section 5.7), or nil for a
    /// UUID of another version.
    fileprivate var version7Milliseconds: UInt64? {
        let bytes = uuid
        guard bytes.6 >> 4 == 7 else { return nil }
        return [bytes.0, bytes.1, bytes.2, bytes.3, bytes.4, bytes.5].reduce(0) { $0 << 8 | UInt64($1) }
    }
}
