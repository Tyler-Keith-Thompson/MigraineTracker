import DependencyInjection
import Foundation

// A random identifier of the app's install, kept beside the person's choice, so PostHog counts one
// person per install rather than one per session. It names no one: drawn at random, never sent
// anywhere but PostHog, never the device's name, the advertising identifier or the vendor's.
// Forgotten when the person opts out, so what they share after opting in again isn't linked to
// what they shared before.
//
// No lock around the read and the write: the one PostHog destination encodes a batch at a time, so
// no two draws race, and forgetting it races only a batch already let through before the opt-out.
/// The anonymous identifier every event sent to PostHog carries as its `distinct_id`: one for the
/// app's install, drawn at random the first time it is asked for, and drawn again once the client
/// forgets it as the person opts out.
struct AnonymousID: Sendable {
    /// The defaults key it is kept under.
    static let key = "usageAnalyticsAnonymousID"

    // A non-Sendable reference held in a Sendable type, as _AnalyticsClient holds it: Apple documents
    // UserDefaults as thread-safe.
    @ConstructorInjected(Container.analyticsDefaults) private var defaults: UserDefaults

    /// The identifier kept, without drawing one: nil before the first is drawn, or once forgotten.
    var kept: UUID? {
        defaults.string(forKey: Self.key).flatMap(UUID.init(uuidString:))
    }

    /// The install's identifier, drawn and kept now when none is kept, or what is kept isn't one.
    func current() -> UUID {
        if let kept {
            return kept
        }
        let drawn = UUID()
        defaults.set(drawn.uuidString, forKey: Self.key)
        return drawn
    }

    /// Forgets the identifier, so the next batch draws another.
    func forget() {
        defaults.removeObject(forKey: Self.key)
    }
}
