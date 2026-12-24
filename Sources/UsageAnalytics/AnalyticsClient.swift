import DependencyInjection
public import Foundation
import Mockable
public import Persistence
public import Trackers

/// How the person uses the app, recorded as typed events only once they opt in.
///
/// Every screen tracks through ``tracker``, which the app sets at the root of its views. Until the
/// person turns usage analytics on, and from the moment they turn it off, the tracker records
/// nothing: no event is collected, written to disk or held in memory for later. Turning it off also
/// drops what was recorded before and not yet handed to the destination. The events never carry the person's pain
/// log, triggers, pressure, location, Health data, risk or anything else about their health.
@Mockable
public protocol AnalyticsClient: Sendable {
    /// The tracker every screen tracks through.
    var tracker: Tracker { get }

    /// Whether the person has turned usage analytics on, on this launch or an earlier one: off
    /// until they do.
    var isGranted: Bool { get }

    /// Turns usage analytics on or off, for this launch and the ones after it.
    ///
    /// Takes effect for every event tracked after the call. Turning it off drops what was recorded
    /// and not yet handed to the destination, from memory and from the disk, even when it is
    /// turned on again before then. Concurrent calls leave the choice kept and the one tracked by
    /// alike: the last call's.
    ///
    /// - Parameter granted: Whether the person opted in.
    func setGranted(_ granted: Bool)

    /// The anonymous ID the events tracked now go under when they are sent to PostHog: nil while
    /// the person doesn't share, and a new one, drawn at random, each time they opt in.
    var anonymousID: UUID? { get }

    /// Starts a new anonymous ID, drawn at random, while the person shares: every event tracked
    /// after the call goes under it, without a session begun before the call, so nothing links it to the
    /// one before. An event tracked before the call still goes under the ID it was tracked under,
    /// however late it is sent. While the person doesn't share, nothing changes.
    func startNewAnonymousID()

    /// Whether the person has turned usage analytics on: ``isGranted`` now, then each change
    /// ``setGranted(_:)`` makes, in order. A call that changes nothing yields nothing.
    ///
    /// Each call returns a stream of its own, which ends once ``finish()`` has ended tracking.
    func grantUpdates() -> AsyncStream<Bool>

    /// Makes every event tracked so far durable: written to the disk and flushed to storage, so it
    /// survives the app being stopped and the device losing power. Call it as the app moves to the
    /// background.
    func synchronize() async

    /// Ends tracking: what was recorded is delivered, or dropped while the person is opted out, and
    /// nothing tracked afterwards is.
    func finish() async
}

extension Container {
    // Cached: one tracker, one consent and one delivery for the app, which every screen shares.
    /// How the person uses the app, which the app's root hands its views the tracker of, and the
    /// onboarding and Settings ask to turn on or off.
    public static let analyticsClient = Factory(scope: .cached) { _AnalyticsClient() as AnalyticsClient }

    // Nil by default, as a module's working default is in memory: the app registers a store on disk.
    // Cached: a store holds its directory's segments open, and two over one directory delete each
    // other's.
    /// Where each record is kept until it is delivered: in memory alone by default.
    public static let analyticsRecordStore = Factory(scope: .cached) { nil as (any RecordStore)? }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the person's choice is kept in.
    package static let analyticsDefaults = Factory { UserDefaults.standard }
}
