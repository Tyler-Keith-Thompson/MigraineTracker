import CloudSync
import DependencyInjection
import os

// Made in the app's init, after it registers the stores on disk and the sync's state file: the sync
// resolves them as it is made.
/// Runs a pass of the sync with the person's other devices each time the app asks, logging where it
/// stopped.
struct DeviceSyncTrigger: Sendable {
    private static let logger = Logger(subsystem: "MigraineTrackerApp", category: "DeviceSyncTrigger")
    @ConstructorInjected(Container.deviceSync) private var deviceSync: DeviceSync

    /// Runs one pass, and waits for it.
    func sync() async {
        do {
            let status = try await deviceSync.run().execute()
            // A pass that couldn't sync at notice, which remote logging sends; the rest at info.
            if case .notSyncing = status {
                Self.logger.notice("Sync: \(String(describing: status), privacy: .public)")
            } else {
                Self.logger.info("Sync: \(String(describing: status), privacy: .public)")
            }
        } catch {
            // Only cancellation: the app left the front mid-pass. The next pass picks up from there.
            Self.logger.debug("Sync was cancelled")
        }
    }
}
