import Afluent
import DependencyInjection
import Foundation
import Mockable

// The user info is a dictionary of Data rather than WatchConnectivity's [String: Any]: Any isn't
// Sendable, so it couldn't cross into the async code that reads it, and every value this app sends
// is Data (MigraineEntry+UserInfo.swift). The conformer keeps a received dictionary's Data values and
// drops the rest, which then reads as a malformed migraine.
//
// The streams are AsyncStreams made with the session rather than Afluent subjects: WatchConnectivity
// hands over what was queued while the app wasn't running as soon as the session activates, possibly
// before anything reads, and an AsyncStream keeps every element until it is read, where a
// PassthroughSubject drops what is sent before its subscriber exists.
//
// There is no stream of transfers that arrived: WatchConnectivity calls a transfer finished once the
// other device's delegate has returned, before the app there has kept what it got (which may fail, or
// be cut short by suspension), so the iPhone sends a receipt of its own instead (MigraineReceipt).
/// The connection between the iPhone app and its Apple Watch app: the seam over WatchConnectivity's
/// `WCSession`.
///
/// What travels is a user info dictionary, which WatchConnectivity queues while the other device is
/// away and delivers once, in order, whether or not the app on it is running. The system encrypts it
/// in transit between the paired devices.
@Mockable
public protocol WatchSession: Sendable {
    /// Starts the session, after which user info can be sent and arrives.
    ///
    /// Call it once, as the app launches, after something reads ``receivedUserInfo`` and
    /// ``failedUserInfo`` or is about to.
    func activate()

    /// Queues `userInfo` for the other device, as work that runs when it is executed.
    ///
    /// The work waits for the session to activate, then hands the dictionary to WatchConnectivity,
    /// which keeps it, across launches too, until it reaches the other device or fails for good.
    /// One that fails arrives on ``failedUserInfo``.
    ///
    /// - Parameter userInfo: What to send.
    /// - Returns: Work that queues the dictionary, and throws ``WatchSessionError/unsupported`` when the
    ///   device can't connect to another, ``WatchSessionError/notActivated`` when the session's last
    ///   activation failed, or `CancellationError` when it was cancelled.
    func transferUserInfo(_ userInfo: [String: Data]) -> any AsynchronousUnitOfWork<Void>

    /// The user info of every transfer this device queued, on this launch or an earlier one, that
    /// hasn't yet reached the other device or failed, as work that runs when it is executed.
    ///
    /// - Returns: Work that waits for the session to activate and yields the dictionaries in the
    ///   order they were queued, and throws as ``transferUserInfo(_:)`` does.
    func outstandingUserInfo() -> any AsynchronousUnitOfWork<[[String: Data]]>

    /// Every user info dictionary the other device sent, in the order it arrived, from the session's
    /// activation on, whether by ``transferUserInfo(_:)`` or
    /// ``transferCurrentComplicationUserInfo(_:)``.
    ///
    /// One reader for as long as the app runs: cancelling the task that reads it ends it for good.
    var receivedUserInfo: AsyncStream<[String: Data]> { get }

    /// Replaces the context the other device reads with `context`, as work that runs when it is
    /// executed.
    ///
    /// The work waits for the session to activate, then hands the dictionary to WatchConnectivity,
    /// which keeps only the newest: one sent before the last reached the other device replaces it,
    /// and the other device gets the newest when it next activates, whether or not its app was
    /// running.
    ///
    /// - Parameter context: What the other device reads.
    /// - Returns: Work that hands over the context, and throws ``WatchSessionError/unsupported`` or
    ///   ``WatchSessionError/notActivated`` as ``transferUserInfo(_:)`` does,
    ///   ``WatchSessionError/counterpartUnavailable`` when no watch is paired or the watch app isn't
    ///   installed, ``WatchSessionError/contextNotUpdated`` when WatchConnectivity refused it for any
    ///   other reason, or `CancellationError` when it was cancelled.
    func updateApplicationContext(_ context: [String: Data]) -> any AsynchronousUnitOfWork<Void>

    /// The context the other device sent: the one waiting when the session activates, if any, then
    /// each newer one as it arrives.
    ///
    /// Only the newest waits to be read: one that arrives before the last was read replaces it.
    /// One reader for as long as the app runs: cancelling the task that reads it ends it for good.
    var receivedApplicationContext: AsyncStream<[String: Data]> { get }

    /// The user info of each transfer this device queued that failed, in the order they did.
    ///
    /// WatchConnectivity doesn't try a failed transfer again; queue it again to.
    ///
    /// One reader for as long as the app runs: cancelling the task that reads it ends it for good.
    var failedUserInfo: AsyncStream<[String: Data]> { get }

    /// The context this device last handed over with ``updateApplicationContext(_:)``, on this launch
    /// or an earlier one, as work that runs when it is executed.
    ///
    /// - Returns: Work that waits for the session to activate and yields the context, empty when none
    ///   was handed over, and throws as ``transferUserInfo(_:)`` does.
    func sentApplicationContext() -> any AsynchronousUnitOfWork<[String: Data]>

    /// How many more times today ``transferCurrentComplicationUserInfo(_:)`` goes with priority, as
    /// work that runs when it is executed; for the iPhone alone.
    ///
    /// - Returns: Work that waits for the session to activate and yields the number, 0 when the
    ///   watch face shows none of the app's complications, and throws as ``transferUserInfo(_:)``
    ///   does, ``WatchSessionError/unsupported`` on the watch.
    func remainingComplicationTransfers() -> any AsynchronousUnitOfWork<Int>

    /// Sends `userInfo` for the watch face with priority, as work that runs when it is executed; for
    /// the iPhone alone.
    ///
    /// The system wakes the watch app in the background to receive it, on ``receivedUserInfo``. Once
    /// ``remainingComplicationTransfers()`` is 0, it goes as ``transferUserInfo(_:)`` sends it.
    ///
    /// - Parameter userInfo: What to send.
    /// - Returns: Work that hands the dictionary over, and throws as ``transferUserInfo(_:)`` does,
    ///   ``WatchSessionError/unsupported`` on the watch.
    func transferCurrentComplicationUserInfo(_ userInfo: [String: Data]) -> any AsynchronousUnitOfWork<Void>

    /// Sends `message` to the other device's app and waits for its answer, as work that runs when it
    /// is executed.
    ///
    /// The work waits for the session to activate, then for the other device to come within reach,
    /// for as long as that takes: give it a time limit. A message from the watch launches the iPhone
    /// app in the background when it isn't running.
    ///
    /// - Parameter message: What to ask.
    /// - Returns: Work that yields the answer, and throws ``WatchSessionError/unreachable`` when the
    ///   other device went out of reach before it got the message,
    ///   ``WatchSessionError/messageNotAnswered`` when it failed in any other way, as
    ///   ``transferUserInfo(_:)`` does when the session isn't active, or `CancellationError` when it
    ///   was cancelled.
    func sendMessage(_ message: [String: Data]) -> any AsynchronousUnitOfWork<[String: Data]>

    /// Every message the other device sent that waits for an answer, in the order it arrived.
    ///
    /// One reader for as long as the app runs: cancelling the task that reads it ends it for good.
    var receivedMessages: AsyncStream<WatchMessage> { get }

    /// Whether the session still has deliveries to hand over: how it stands once the session is
    /// active, then each change, until the task reading it is cancelled; for the watch alone.
    ///
    /// - Returns: `true` while deliveries wait and `false` once none does. It ends at once when the
    ///   session's activation fails or the device can't connect to another.
    func contentPending() -> AsyncStream<Bool>

    /// Waits until everything handed over so far on ``receivedApplicationContext`` and
    /// ``receivedUserInfo`` has been dealt with, as work that runs when it is executed.
    ///
    /// A delivery has been dealt with once its stream's reader asks for the next one.
    ///
    /// - Returns: Work that ends then, and throws `CancellationError` when it was cancelled.
    func deliveriesHandled() -> any AsynchronousUnitOfWork<Void>
}

extension Container {
    // Cached: WCSession has one delegate, the conformer, which holds the streams every delivery is
    // read from; a second conformer would take the delegate from the first.
    /// The connection between the iPhone app and its Apple Watch app.
    public static let watchSession = Factory(scope: .cached) { _WatchSession() as WatchSession }
}
