import Afluent
import Clocks
import DependencyInjection
import EnvelopeEncryption
import Mockable
import Telemetry

/// The data key, shared between the person's own devices through their private iCloud database,
/// sealed to each device's key: never in the clear, and never as a synced Keychain item.
///
/// Each device publishes its X-Wing public key. A device that holds a key wraps it for each device
/// that lacks it, by HPKE with X-Wing (ML-KEM-768 and X25519), bound to that device and that key,
/// and a device takes the keys wrapped for it into its own Keychain. A device that finds another's
/// key makes none of its own; one that finds none, or the first, makes it. With no iCloud account
/// a device keeps its own key alone.
@Mockable
public protocol DataKeySharing: Sendable {
    /// One pass of key sharing, as work that runs when it is executed; passes run one at a time,
    /// each for at most fifteen seconds from when its turn comes.
    ///
    /// Run it at launch, each time the app comes to the front and in a background refresh, before
    /// the stores need their key.
    ///
    /// - Returns: Work that yields where this device's key stands. It throws
    ///   ``KeySharingError/timedOut`` when the pass ran past its bound and was stopped,
    ///   `CancellationError` when it was cancelled, by the task executing it or by iCloud (a pass
    ///   still waiting its turn then never runs, and a running one stops where it stands), and
    ///   another ``KeySharingError`` when the pass stopped on its own. The creation gate is left as
    ///   it was by a pass stopped or cancelled before the zone answered. Running it again picks up
    ///   where it stopped.
    func run() -> any AsynchronousUnitOfWork<KeySharingOutcome>
}

/// How long key sharing may take.
package enum DataKeySharingBound {
    // A pass is a handful of CloudKit round trips (the account, a page or two of changes, a zone
    // and one save), each well under a second on a working network; one that fails fast offline
    // throws networkFailure instead. Fifteen seconds outlasts a slow link, keeps the wait of a
    // fill that needs the pass first (a device with no key yet) short, and leaves half of the
    // roughly thirty seconds a background refresh gets to the fill after it.
    /// The longest one pass runs, on `Container.keySharingClock`.
    package static let pass = Duration.seconds(15)
}

// Passes run through one queue: a pass at launch and one as the app comes to the front could
// otherwise both find no zone and both make it, each with an envelope of its own.
// The queue's jobs run in the queue's own task, which no caller's cancellation reaches, so the
// pass is built as work before it is queued and cancelled from the caller's cancellation handler:
// work cancelled before its turn throws at once without running, and a running pass is cancelled
// where it stands. The bound starts with the pass, not with the wait for its turn, which the
// bound of the pass ahead already limits.
struct _DataKeySharing: DataKeySharing {
    // Each pass a span and a duration from when its turn comes, as its bound runs, a failure (a
    // timeout among them) counted by its error's case. Timed by the system's clock rather than the
    // bound's, which tests move by hand.
    private static let timing = StageTiming(subsystem: "KeySharing", category: "DataKeySharing")
    @ConstructorInjected(Container.keySharingDatabase) private var database: KeySharingDatabase
    @ConstructorInjected(Container.dataKeyStore) private var dataKeyStore: DataKeyStore
    @ConstructorInjected(Container.dataKeyCreationGate) private var creationGate: DataKeyCreationGate
    @ConstructorInjected(Container.keySharingClock) private var clock: AnyClock<Duration>
    private let passes = SerialTaskQueue()

    func run() -> any AsynchronousUnitOfWork<KeySharingOutcome> {
        let pass = KeySharingPass(database: database, dataKeyStore: dataKeyStore, creationGate: creationGate)
        let bounded = DeferredTask { try await pass.run() }
            .timeout(DataKeySharingBound.pass, clock: clock, customError: KeySharingError.timedOut)
        let passes = passes
        return DeferredTask {
            do {
                return try await withTaskCancellationHandler {
                    try await passes.enqueue {
                        try await Self.timing.measure("Sharing the data keys") { try await bounded.execute() }
                    }
                } onCancel: {
                    bounded.cancel()
                }
            } catch KeySharingError.cancelled {
                // As every other unit of work in the app says it.
                throw CancellationError()
            }
        }
    }
}

extension Container {
    // Cached: one queue of passes for as long as the app runs.
    /// The key sharing the app runs at launch, each time it comes to the front and in a background
    /// refresh.
    ///
    /// Tests register a `MockDataKeySharing`.
    public static let dataKeySharing = Factory(scope: .cached) { _DataKeySharing() as DataKeySharing }

    // Unique: a clock holds nothing.
    /// The clock a pass of key sharing is bounded on: fifteen seconds a pass.
    ///
    /// Tests register a `TestClock` to run a pass past its bound.
    public static let keySharingClock = Factory { AnyClock(ContinuousClock()) }
}
