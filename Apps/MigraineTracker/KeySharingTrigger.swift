import DependencyInjection
import EnvelopeEncryption
import KeySharing
import os

// Made in the app's init, after it registers the held creation gate: the key sharing resolves the
// gate as it is made, and one made before the registration would open another gate than the one the
// stores wait on.
/// Runs a pass of key sharing each time the app asks, logging where it stopped.
struct KeySharingTrigger: Sendable {
    private static let logger = Logger(subsystem: "MigraineTrackerApp", category: "KeySharingTrigger")
    @ConstructorInjected(Container.dataKeySharing) private var keySharing: DataKeySharing
    @ConstructorInjected(Container.dataKeyStore) private var dataKeyStore: DataKeyStore

    /// Runs one pass, and waits for it: at most the pass's bound past the one ahead of it.
    func share() async {
        do {
            let outcome = try await keySharing.run().execute()
            Self.logger.info("Key sharing: \(String(describing: outcome), privacy: .public)")
        } catch is CancellationError, KeySharingError.cancelled {
            Self.logger.debug("Key sharing was cancelled")
        } catch {
            // The next pass, when the app next comes to the front, tries again.
            Self.logger.notice("Key sharing stopped: \(String(describing: error), privacy: .public)")
        }
    }

    // Off the main actor: it reads the Keychain and unwraps the keys held.
    /// Whether this device holds a data key already, so what the stores keep has a key to be sealed
    /// under whatever a pass finds; false when the Keychain can't say, as before the first unlock.
    @concurrent
    func holdsDataKey() async -> Bool {
        (try? dataKeyStore.dataKey()) != nil
    }

    /// Runs a pass when this device holds no data key, and waits for it: the pass may bring the key
    /// another device shares, or open the creation gate.
    func shareUnlessHoldingDataKey() async {
        guard await !holdsDataKey() else { return }
        await share()
    }
}
