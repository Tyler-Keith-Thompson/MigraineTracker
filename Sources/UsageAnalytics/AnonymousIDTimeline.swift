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
        timeline.periods.append(Period(start: date, id: id))
        timeline.periods = Array(timeline.periods.suffix(Self.capacity))
        return timeline
    }
}
