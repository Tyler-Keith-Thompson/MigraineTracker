import DependencyInjection
import EnvelopeEncryption
import Foundation

// The few lines the other stores have for the same job, rather than a module they share: the
// record is the app's own, not the person's health data, so it makes a key only as the app's
// records do (.background), and passes over an item under a key no longer held rather than
// stopping, as nothing in it is worth more than a fresh start.
/// Where the store gets the keys its items are sealed and opened with.
protocol SharingRecordKeys: Sendable {
    /// The key new items are sealed under: the data key every device picks alike, made when none
    /// is kept and the key's creation gate lets the app's own records make one.
    ///
    /// - Throws: ``SharingRecordError/dataKeyUnavailable`` when it can't be read or made for now.
    func sealingKey() throws(SharingRecordError) -> DataKey

    /// The held key whose identifier is `identifier`, to open an item sealed under it.
    ///
    /// - Returns: The key, or nil when this device holds none with that identifier.
    /// - Throws: ``SharingRecordError/dataKeyUnavailable`` when the keys held can't be read for now.
    func key(identifiedBy identifier: Data) throws(SharingRecordError) -> DataKey?
}

// A store in memory dies with the process, and its key with it, so the Keychain isn't asked: the
// default store then needs no Keychain, in tests and previews alike.
/// A key made with the store and gone with it, for a store kept in memory.
struct EphemeralKeys: SharingRecordKeys {
    private let key = DataKey()

    func sealingKey() throws(SharingRecordError) -> DataKey {
        key
    }

    func key(identifiedBy identifier: Data) throws(SharingRecordError) -> DataKey? {
        identifier == key.identifier ? key : nil
    }
}

/// The data keys kept in the Keychain, for a store kept in a file.
struct KeychainKeys: SharingRecordKeys {
    @ConstructorInjected(Container.dataKeyStore) private var dataKeyStore: DataKeyStore

    func sealingKey() throws(SharingRecordError) -> DataKey {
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

    func key(identifiedBy identifier: Data) throws(SharingRecordError) -> DataKey? {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey(identifiedBy: identifier)
        } catch .missing {
            return nil
        } catch .cannotUnwrap {
            // A key that no longer unwraps opens nothing ever again: its items are passed over.
            return nil
        } catch {
            throw .dataKeyUnavailable
        }
    }
}
