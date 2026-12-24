import DependencyInjection
import Foundation

// The identifiers are random, kept beside the person's choice, so PostHog counts one person per
// identifier rather than one per session. They name no one: drawn at random, never sent anywhere but
// PostHog, never the device's name, the advertising identifier or the vendor's. A new one is drawn as
// the person opts in and as they ask for one, so what they share after isn't linked to what they
// shared before.
//
// No lock here: the client is the one writer, and writes only under its decision's lock; the
// encoder only reads, a whole timeline a value, and looks each record up by its own time, which a
// change written meanwhile never moves to another identifier.
/// The install's ``AnonymousIDTimeline``, kept in the analytics defaults.
struct AnonymousIDStore: Sendable {
    /// The defaults key the timeline is kept under.
    static let key = "usageAnalyticsAnonymousIDs"

    /// The defaults key the one identifier an earlier version kept is under, until it moves into the
    /// timeline.
    static let earlierKey = "usageAnalyticsAnonymousID"

    // A non-Sendable reference held in a Sendable type, as _AnalyticsClient holds it: Apple documents
    // UserDefaults as thread-safe.
    @ConstructorInjected(Container.analyticsDefaults) private var defaults: UserDefaults

    /// The timeline kept: empty before one is kept, or when what is kept doesn't decode.
    var timeline: AnonymousIDTimeline {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(AnonymousIDTimeline.self, from: $0) } ?? AnonymousIDTimeline()
    }

    /// Keeps `timeline` in place of the one kept.
    ///
    /// - Parameter timeline: The timeline to keep.
    func keep(_ timeline: AnonymousIDTimeline) {
        // Encoding plain dates and identifiers can't fail; were it to, the timeline kept stays, and
        // the records it doesn't cover are left out rather than sent under the wrong identifier.
        guard let data = try? JSONEncoder().encode(timeline) else { return }
        defaults.set(data, forKey: Self.key)
    }

    // An install that shared before the timeline existed sent every event under one identifier: it
    // covers every record tracked until now, so a record waiting in the store goes under it still.
    /// The timeline kept, with the identifier an earlier version kept moved into it as the one events
    /// went under since the beginning, when no timeline is kept yet.
    ///
    /// - Returns: The timeline, which is also kept.
    func movingEarlierID() -> AnonymousIDTimeline {
        guard defaults.data(forKey: Self.key) == nil,
              let earlier = defaults.string(forKey: Self.earlierKey).flatMap(UUID.init(uuidString:))
        else {
            defaults.removeObject(forKey: Self.earlierKey)
            return timeline
        }
        let moved = AnonymousIDTimeline().starting(earlier, at: .distantPast)
        keep(moved)
        defaults.removeObject(forKey: Self.earlierKey)
        return moved
    }
}
