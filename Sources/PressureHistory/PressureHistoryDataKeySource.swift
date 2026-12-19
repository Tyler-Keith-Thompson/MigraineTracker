import DependencyInjection
import EnvelopeEncryption
import Foundation

/// Where a store gets the key its readings are sealed under.
protocol PressureHistoryDataKeySource: Sendable {
    /// The key to seal and open the store's readings with.
    ///
    /// - Parameters:
    ///   - sealedReadingsExist: Whether the store holds readings sealed already, which a new key
    ///     couldn't open.
    ///   - purpose: What the store is opened for, which decides whether a key may be made while the
    ///     ``/EnvelopeEncryption/DataKeyCreationGate`` is held.
    /// - Throws: ``PressureHistoryError/missingDataKey`` when sealed readings exist and no key is
    ///   kept, ``PressureHistoryError/cannotUnwrapDataKey`` when the kept key doesn't open with
    ///   this device's key, or ``PressureHistoryError/dataKeyUnavailable`` when the key can't be
    ///   read or made otherwise.
    func dataKey(sealedReadingsExist: Bool, for purpose: DataKeyCreationGate.Purpose) throws(PressureHistoryError) -> DataKey

    /// The held key whose ``/EnvelopeEncryption/DataKey/identifier`` is `identifier`, to open a
    /// record sealed under a key other than the one ``dataKey(sealedReadingsExist:for:)`` gives.
    ///
    /// - Throws: ``PressureHistoryError/wrongDataKey`` when no key with that identifier is held,
    ///   ``PressureHistoryError/cannotUnwrapDataKey`` when the kept keys don't open with this
    ///   device's key, or ``PressureHistoryError/dataKeyUnavailable`` when they can't be read
    ///   otherwise.
    func dataKey(identifiedBy identifier: Data) throws(PressureHistoryError) -> DataKey

    /// The key ``dataKey(sealedReadingsExist:for:)`` gives when one is held, never making one.
    ///
    /// - Returns: The key, or nil when none is kept.
    /// - Throws: ``PressureHistoryError/cannotUnwrapDataKey`` when the kept key doesn't open with
    ///   this device's key, or ``PressureHistoryError/dataKeyUnavailable`` when it can't be read
    ///   otherwise.
    func heldDataKey() throws(PressureHistoryError) -> DataKey?
}

// A store in memory dies with the process, and its key with it, so the Keychain isn't asked: the
// default store then needs no Keychain, in tests and previews alike.
/// A key made with the store and gone with it, for a store kept in memory.
struct EphemeralDataKey: PressureHistoryDataKeySource {
    private let key = DataKey()

    func dataKey(sealedReadingsExist: Bool, for purpose: DataKeyCreationGate.Purpose) throws(PressureHistoryError) -> DataKey {
        key
    }

    func dataKey(identifiedBy identifier: Data) throws(PressureHistoryError) -> DataKey {
        guard identifier == key.identifier else { throw .wrongDataKey }
        return key
    }

    func heldDataKey() throws(PressureHistoryError) -> DataKey? {
        key
    }
}

/// The data key kept in the Keychain, for a store kept in a file; made the first time, while the
/// store holds no sealed readings.
struct KeychainDataKey: PressureHistoryDataKeySource {
    @ConstructorInjected(Container.dataKeyStore) private var dataKeyStore: DataKeyStore

    func dataKey(sealedReadingsExist: Bool, for purpose: DataKeyCreationGate.Purpose) throws(PressureHistoryError) -> DataKey {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey()
        } catch .missing {
            // Never a new key over sealed readings: they would stay sealed under the lost one, and
            // the new readings beside them would look like a whole history that isn't.
            guard !sealedReadingsExist else { throw .missingDataKey }
            do throws(DataKeyError) {
                return try dataKeyStore.makeDataKey(for: purpose)
            } catch .alreadyExists {
                // The other store made it between the read above and this call, as both can on the
                // first launch: it is the one key, so read it rather than fail the first save.
                do throws(DataKeyError) {
                    return try dataKeyStore.dataKey()
                } catch {
                    throw PressureHistoryError(error)
                }
            } catch {
                throw PressureHistoryError(error)
            }
        } catch {
            throw PressureHistoryError(error)
        }
    }

    func dataKey(identifiedBy identifier: Data) throws(PressureHistoryError) -> DataKey {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey(identifiedBy: identifier)
        } catch .missing {
            throw .wrongDataKey
        } catch {
            throw PressureHistoryError(error)
        }
    }

    func heldDataKey() throws(PressureHistoryError) -> DataKey? {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey()
        } catch .missing {
            return nil
        } catch {
            throw PressureHistoryError(error)
        }
    }
}

extension PressureHistoryError {
    // An unwrap failure apart from the rest: it comes from what the Keychain holds, which no later
    // call changes, where a locked or failing Keychain can come right.
    /// What `error`, from reading or making the data key, means to the store.
    fileprivate init(_ error: DataKeyError) {
        switch error {
        case .cannotUnwrap: self = .cannotUnwrapDataKey
        case .missing, .alreadyExists, .locked, .awaitingSharedKey, .failure: self = .dataKeyUnavailable
        }
    }
}
