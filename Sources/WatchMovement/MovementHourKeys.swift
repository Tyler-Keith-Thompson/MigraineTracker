import DependencyInjection
import EnvelopeEncryption
import Foundation

// The few lines the other stores have for the same job, rather than a module they share. No person
// waits on an hour of movement, so it makes a key only as the app's own records do (.background),
// and passes over an hour under a key no longer held rather than stopping, as the watch's next
// hours are worth more than the ones lost.
/// Where the store gets the keys its hours are sealed and opened with.
protocol MovementHourKeys: Sendable {
    /// The key new hours are sealed under: the data key every device picks alike, made when none
    /// is kept and the key's creation gate lets the app's own records make one.
    ///
    /// - Throws: ``MovementHourStoreError/dataKeyUnavailable`` when it can't be read or made for now.
    func sealingKey() throws(MovementHourStoreError) -> DataKey

    /// The held key whose identifier is `identifier`, to open an hour sealed under it.
    ///
    /// - Returns: The key, or nil when this device holds none with that identifier.
    /// - Throws: ``MovementHourStoreError/dataKeyUnavailable`` when the keys held can't be read for now.
    func key(identifiedBy identifier: Data) throws(MovementHourStoreError) -> DataKey?
}

// A store in memory dies with the process, and its key with it, so the Keychain isn't asked: the
// default store then needs no Keychain, in tests and previews alike.
/// A key made with the store and gone with it, for a store kept in memory.
struct EphemeralKeys: MovementHourKeys {
    private let key = DataKey()

    func sealingKey() throws(MovementHourStoreError) -> DataKey {
        key
    }

    func key(identifiedBy identifier: Data) throws(MovementHourStoreError) -> DataKey? {
        identifier == key.identifier ? key : nil
    }
}

/// The data keys kept in the Keychain, for a store kept in a file.
struct KeychainKeys: MovementHourKeys {
    @ConstructorInjected(Container.dataKeyStore) private var dataKeyStore: DataKeyStore

    func sealingKey() throws(MovementHourStoreError) -> DataKey {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey()
        } catch .missing {
            do throws(DataKeyError) {
                return try dataKeyStore.makeDataKey(for: .background)
            } catch .alreadyExists {
                // Another store made it between the read above and this call: it is the one key.
                guard let key = try? dataKeyStore.dataKey() else { throw .dataKeyUnavailable }
                return key
            } catch {
                throw .dataKeyUnavailable
            }
        } catch {
            throw .dataKeyUnavailable
        }
    }

    func key(identifiedBy identifier: Data) throws(MovementHourStoreError) -> DataKey? {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey(identifiedBy: identifier)
        } catch .missing {
            return nil
        } catch .cannotUnwrap {
            // A key that no longer unwraps opens nothing ever again: its hours are passed over.
            return nil
        } catch {
            throw .dataKeyUnavailable
        }
    }
}
