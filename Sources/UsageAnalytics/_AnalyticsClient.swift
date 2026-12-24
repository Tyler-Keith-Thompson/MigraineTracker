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
    private let anonymousIDs = AnonymousIDStore()
    // The tracker's clock and each new identifier's, so every event is stamped before or after a
    // change of identifier as it was tracked before or after it.
    private let timestamps: MonotonicTimestamps
    @ConstructorInjected(Container.analyticsDestination) private var destination: AnalyticsDestination
    @ConstructorInjected(Container.analyticsServerDestination) private var server: AnalyticsDestination
    @ConstructorInjected(Container.analyticsRecordStore) private var store: (any RecordStore)?
    let tracker: Tracker
    private let consent: Consent
    // The one delivery, for as long as the app runs: one reader of the tracker's records.
    private let delivering: Task<Void, Never>
    // A Mutex rather than an actor: setGranted is synchronous, and a decision holds it only for
    // defaults writes and a consent change. It keeps what the defaults say, the anonymous identifier
    // and what the consent gates by the same however setGranted's and startNewAnonymousID's callers
    // interleave; the identifiers are written under it alone.
    private let decision = Mutex(())

    init() {
        // Through the macros' stored resolvers, since the properties are computed through self,
        // which can't be read until every stored property has a value.
        let granted = _defaults.wrappedValue.bool(forKey: Self.key)
        // Before the delivery starts, so the encoder never reads a timeline the choice doesn't match:
        // an identifier while sharing is on, none while it is off.
        let timeline = anonymousIDs.movingEarlierID()
        let timestamps = MonotonicTimestamps(after: timeline.latestStart ?? .distantPast)
        let following = timeline.starting(granted ? timeline.current ?? UUID() : nil, at: timestamps.next())
        if following != timeline {
            anonymousIDs.keep(following)
        }
        let consent = Consent(Self.statuses(granted: granted))
        // Sessions, whose key lives in memory and nowhere else, drawn at random, and the app's and
        // the system's versions, which tell a bug of one release from another's; kept with each
        // record, so one sent after an update keeps the version it was tracked in. Rejected for
        // now: the device, locale and network enrichers, which say more about the person's iPhone
        // and where they are than any question asked yet needs.
        let enrichers: [Enricher] = [.sessions(), .application(), .operatingSystem()]
        let now = { @Sendable in timestamps.next() }
        let tracker = _store.wrappedValue.map { Tracker(store: $0, consent: consent, enrichers: enrichers, now: now) }
            ?? Tracker(consent: consent, enrichers: enrichers, now: now)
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
        self.timestamps = timestamps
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
            // forgets it, and PostHog's HTTPDestination makes no further attempt with a batch it is
            // still sending. What they share after opting in again goes under a new identifier, in
            // a session of its own, which nothing links to the one before. The identifier starts
            // before the consent is granted, and stops after it is denied, so every event let
            // through was stamped within an identifier's time.
            let timeline = anonymousIDs.timeline
            if granted {
                if timeline.current == nil {
                    // Queued before the grant, which the tracker takes in the same order, so the
                    // session's end goes while sharing is still off and is dropped with it.
                    tracker.endSession()
                }
                anonymousIDs.keep(timeline.starting(timeline.current ?? UUID(), at: timestamps.next()))
                consent.grant(.analytics)
            } else {
                consent.deny(.analytics)
                anonymousIDs.keep(timeline.starting(nil, at: timestamps.next()))
            }
        }
    }

    var anonymousID: UUID? {
        anonymousIDs.timeline.current
    }

    func startNewAnonymousID() {
        decision.withLock { _ in
            let timeline = anonymousIDs.timeline
            // While sharing is off there is none to replace: opting in draws a new one.
            guard timeline.current != nil else { return }
            // Queued in order with the events tracked around it, before the new identifier's start
            // is read from the clock: one tracked before the call keeps the session and the
            // identifier it was tracked in (its end, stamped at the session's last event, goes
            // under that identifier too), and one tracked after starts a session under the new one,
            // so no session's identifier is sent beside both. Calls that race with tracking on
            // another thread can put an event in the new session under the old identifier; the
            // app tracks and calls this from the main actor, so they never interleave.
            tracker.endSession()
            anonymousIDs.keep(timeline.starting(UUID(), at: timestamps.next()))
        }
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
