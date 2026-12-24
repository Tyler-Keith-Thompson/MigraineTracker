import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Hunches
import Mockable
import MigraineLog
import PressureHistory
import Telemetry

/// The person's pressure history, pain log and hunches, kept the same on each of their devices
/// through their private iCloud database, every record sealed under the data key the devices share.
///
/// Each record travels as its store keeps it, sealed, with its kind and the hour it is filed in
/// sealed beside it: only an opaque name, the envelope's layout and the key's identifier are in
/// the clear. Readings and summaries are kept
/// once each, by name; each pain entry and each hunch is the version changed last, and a deleted one
/// stays deleted. With no iCloud account, or while iCloud fails, everything works on the device alone,
/// and a later pass sends what wasn't sent.
@Mockable
public protocol DeviceSync: Sendable {
    /// Where syncing stood after the last pass this launch, or nil before one ended.
    var status: SyncStatus? { get }

    /// Whether syncing stands as on a device that has never synced: on, with no iCloud account
    /// taken. False once a pass has taken an account, on this launch or an earlier one, and once
    /// the person turned syncing off; true when the state kept can't be read.
    var isUntouched: Bool { get }

    /// Where syncing stands after each pass that ends from this call on, as it ends, until the
    /// task reading it is cancelled.
    ///
    /// Every pass's arrives, the same status again included; one that ended before the call
    /// doesn't. A pass that was cancelled tells nothing.
    ///
    /// - Returns: The statuses, in the order the passes ended.
    func statusUpdates() -> AsyncStream<SyncStatus>

    /// One pass, as work that runs when it is executed: what changed in iCloud is kept, and what
    /// changed here is sent. Passes run one at a time.
    ///
    /// Run it at launch and each time the app comes to the front, after key sharing.
    ///
    /// - Returns: Work that yields where syncing stands after the pass; it throws only
    ///   `CancellationError`, when it was cancelled, or when syncing was turned off meanwhile (a
    ///   pass still waiting its turn then never runs, and a running one stops between steps; what
    ///   it kept stays kept).
    func run() -> any AsynchronousUnitOfWork<SyncStatus>

    /// Turns syncing on or off, as work that runs when it is executed, in turn with the passes.
    ///
    /// Off stops the pass running and those waiting their turn at once, then stops syncing and
    /// forgets the iCloud account. On takes the account the device is signed in to now, merging
    /// this device's records with that account's, and runs a pass. Once executed, the change runs
    /// to its end whatever becomes of its caller: cancelling the work stops only the wait for it.
    ///
    /// - Parameter enabled: Whether to sync.
    /// - Returns: Work that yields where syncing stands then, and throws `CancellationError` when
    ///   its caller stopped waiting, or when an off asked for later stopped this on.
    func setEnabled(_ enabled: Bool) -> any AsynchronousUnitOfWork<SyncStatus>
}

// The passes and changes run through one queue (SyncPasses), which a pass at launch and one as the
// app comes to the front need: they would otherwise send the same records twice and write the state
// over each other. No bound on a pass: a first sync of a long history takes as long as it takes,
// and each round of it is kept as it ends.
struct _DeviceSync: DeviceSync {
    // Each pass a span and a duration, its problem, which a pass says rather than throws, counted by
    // its case. Timed by the system's clock: a pass waits on nothing of its own.
    private static let timing = StageTiming(subsystem: "CloudSync", category: "DeviceSync")
    @ConstructorInjected(Container.recordSync) private var recordSync: RecordSync
    @ConstructorInjected(Container.syncStateStore) private var stateStore: SyncStateStore
    @ConstructorInjected(Container.dataKeyStore) private var dataKeyStore: DataKeyStore
    @ConstructorInjected(Container.pressureHistoryStore) private var history: PressureHistoryStore
    @ConstructorInjected(Container.migraineLogStore) private var log: MigraineLogStore
    @ConstructorInjected(Container.hunchStore) private var hunches: HunchStore
    private let passes = SyncPasses()
    private let unkept = UnkeptArrivals()

    var status: SyncStatus? {
        passes.status
    }

    func statusUpdates() -> AsyncStream<SyncStatus> {
        passes.statusUpdates()
    }

    // Read from the state the passes keep rather than through the queue: a read waiting its turn
    // behind a first sync would hold the onboarding, and the answer only says whether the person
    // has used syncing at all, which a pass running now can't take back.
    var isUntouched: Bool {
        guard let data = try? stateStore.read(), let state = try? PropertyListDecoder().decode(SyncState.self, from: data) else {
            return true
        }
        return state.enabled && state.account == nil
    }

    func run() -> any AsynchronousUnitOfWork<SyncStatus> {
        let pass = pass
        let passes = passes
        return DeferredTask {
            try await passes.run {
                try await Self.timing.measure("Syncing with the other devices") {
                    let status = try await pass.run()
                    if case .notSyncing(let problem) = status {
                        Self.timing.countFailure(of: "Syncing with the other devices", problem)
                    }
                    return status
                }
            }
        }
    }

    func setEnabled(_ enabled: Bool) -> any AsynchronousUnitOfWork<SyncStatus> {
        let pass = pass
        let passes = passes
        return DeferredTask { try await passes.change(stoppingTheOthers: !enabled) { try await pass.setEnabled(enabled) } }
    }

    private var pass: SyncPass {
        SyncPass(
            recordSync: recordSync,
            stateStore: stateStore,
            dataKeyStore: dataKeyStore,
            history: history,
            log: log,
            hunches: hunches,
            unkept: unkept
        )
    }
}

extension Container {
    // Cached: one queue of passes for as long as the app runs.
    /// The sync the app runs at launch and each time it comes to the front, and Settings turns on
    /// and off.
    ///
    /// Tests register a `MockDeviceSync`.
    public static let deviceSync = Factory(scope: .cached) { _DeviceSync() as DeviceSync }
}
