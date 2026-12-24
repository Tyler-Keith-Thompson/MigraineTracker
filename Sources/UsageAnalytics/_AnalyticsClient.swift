import Afluent
import DependencyInjection
import Destinations
import Events
import Foundation
import os
import Persistence
import Sessions
import StandardContext
import Synchronization
import Trackers

// A final class rather than a struct, to hold the Mutex its decisions are made under, which a
// copyable struct can't.
final class _AnalyticsClient: AnalyticsClient {
    private static let logger = Logger(subsystem: "UsageAnalytics", category: "AnalyticsClient")
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.analyticsDefaults) private var defaults: UserDefaults
    // Made with the client, in its container, as a screen reads it from a task outside any.
    private let anonymousIdentifier = AnonymousID()
    @ConstructorInjected(Container.analyticsDestination) private var destination: AnalyticsDestination
    @ConstructorInjected(Container.analyticsServerDestination) private var server: AnalyticsDestination
    @ConstructorInjected(Container.analyticsRecordStore) private var store: (any RecordStore)?
    let tracker: Tracker
    private let consent: Consent
    // The one delivery, for as long as the app runs: one reader of the tracker's records.
    private let delivering: Task<Void, Never>
    // A Mutex rather than an actor: setGranted is synchronous, and a decision holds it only for a
    // defaults write and a consent change. It keeps what the defaults say and what the consent
    // gates by the same however setGranted's callers interleave.
    private let decision = Mutex(())

    init() {
        // Through the macros' stored resolvers, since the properties are computed through self,
        // which can't be read until every stored property has a value.
        let consent = Consent(Self.statuses(granted: _defaults.wrappedValue.bool(forKey: Self.key)))
        // Sessions, whose key lives in memory and nowhere else, drawn at random, and the app's and
        // the system's versions, which tell a bug of one release from another's; kept with each
        // record, so one sent after an update keeps the version it was tracked in. Rejected for
        // now: the device, locale and network enrichers, which say more about the person's iPhone
        // and where they are than any question asked yet needs.
        let enrichers: [Enricher] = [.sessions(), .application(), .operatingSystem()]
        let tracker = _store.wrappedValue.map { Tracker(store: $0, consent: consent, enrichers: enrichers) }
            ?? Tracker(consent: consent, enrichers: enrichers)
        // A record at a time, to the device's destination and the server's alike, each with a
        // buffer of its own. The app tracks a few events a session, so a request each costs
        // little, and each record is forgotten on the disk as soon as PostHog takes it. Rejected:
        // Traffluent's batch(), 20 records or 30 seconds, which would hold each record, the
        // drawer's too, for a request saved every few events.
        let delivery = tracker.records
            .batch(strategy: .count(1))
            .deliver(
                to: AnalyticsDestinationAdapter(destination: _destination.wrappedValue),
                AnalyticsDestinationAdapter(destination: _server.wrappedValue)
            )
        self.consent = consent
        self.tracker = tracker
        delivering = Task {
            do {
                try await delivery.execute()
            } catch is CancellationError {
                // Nothing cancels it but the process ending.
                Self.logger.debug("The analytics delivery stopped")
            } catch {
                Self.logger.error("The analytics delivery failed: \(String(describing: error), privacy: .private)")
            }
        }
    }

    var isGranted: Bool {
        // Nothing kept, as on a first launch, reads as off.
        decision.withLock { _ in defaults.bool(forKey: Self.key) }
    }

    func setGranted(_ granted: Bool) {
        decision.withLock { _ in
            defaults.set(granted, forKey: Self.key)
            // Denying drops what the tracker holds and collects nothing after; what it had already
            // let through and no destination has been handed yet, on disk or on its way,
            // Traffluent's delivery leaves out, even once the person opts in again, so the store
            // forgets it.
            if granted {
                consent.grant(.analytics)
            } else {
                consent.deny(.analytics)
                // What they share after opting in again isn't linked to what they shared before:
                // PostHog's destination draws another identifier.
                anonymousIdentifier.forget()
            }
        }
    }

    var anonymousID: UUID? {
        anonymousIdentifier.kept
    }

    // Under the decision's lock, as an opt-out forgets it too.
    func startNewAnonymousID() {
        decision.withLock { _ in anonymousIdentifier.forget() }
    }

    func grantUpdates() -> AsyncStream<Bool> {
        // Traffluent's consent says it as each decision is made, in order, under its own lock, and
        // only the analytics category is ever granted.
        let statuses = consent.statuses(of: .analytics)
        return AsyncStream { continuation in
            let following = Task {
                for await status in statuses {
                    continuation.yield(status == .granted)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in following.cancel() }
        }
    }

    func synchronize() async {
        await tracker.flush()
        store?.synchronize()
    }

    func finish() async {
        await tracker.finish()
        await delivering.value
    }

    /// The defaults key the person's choice is kept under.
    static let key = "usageAnalyticsGranted"

    // Every category Traffluent names is decided, never undecided: an undecided category's events
    // are held in memory until a decision, and the person's silence is a no. Only analytics is
    // ever granted, as it is the one category the person is asked about.
    /// The consent's statuses when the person has, or hasn't, opted in.
    static func statuses(granted: Bool) -> [ConsentCategory: ConsentStatus] {
        [
            .analytics: granted ? .granted : .denied,
            .advertising: .denied,
            .functional: .denied,
            .personalization: .denied
        ]
    }
}
