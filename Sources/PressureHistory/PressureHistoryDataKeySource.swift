import DependencyInjection
import EnvelopeEncryption

/// Where a store gets the key its readings are sealed under.
protocol PressureHistoryDataKeySource: Sendable {
    /// The key to seal and open the store's readings with.
    ///
    /// - Parameter sealedReadingsExist: Whether the store holds readings sealed already, which a
    ///   new key couldn't open.
    /// - Throws: ``PressureHistoryError/missingDataKey`` when sealed readings exist and no key is
    ///   kept, ``PressureHistoryError/cannotUnwrapDataKey`` when the kept key doesn't open with
    ///   this device's key, or ``PressureHistoryError/dataKeyUnavailable`` when the key can't be
    ///   read or made otherwise.
    func dataKey(sealedReadingsExist: Bool) throws(PressureHistoryError) -> DataKey
}

// A store in memory dies with the process, and its key with it, so the Keychain isn't asked: the
// default store then needs no Keychain, in tests and previews alike.
/// A key made with the store and gone with it, for a store kept in memory.
struct EphemeralDataKey: PressureHistoryDataKeySource {
    private let key = DataKey()

    func dataKey(sealedReadingsExist: Bool) throws(PressureHistoryError) -> DataKey {
        key
    }
}

/// The data key kept in the Keychain, for a store kept in a file; made the first time, while the
/// store holds no sealed readings.
struct KeychainDataKey: PressureHistoryDataKeySource {
    @ConstructorInjected(Container.dataKeyStore) private var dataKeyStore: DataKeyStore

    func dataKey(sealedReadingsExist: Bool) throws(PressureHistoryError) -> DataKey {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey()
        } catch .missing {
            // Never a new key over sealed readings: they would stay sealed under the lost one, and
            // the new readings beside them would look like a whole history that isn't.
            guard !sealedReadingsExist else { throw .missingDataKey }
            do throws(DataKeyError) {
                return try dataKeyStore.makeDataKey()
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
}

extension PressureHistoryError {
    // An unwrap failure apart from the rest: it comes from what the Keychain holds, which no later
    // call changes, where a locked or failing Keychain can come right.
    /// What `error`, from reading or making the data key, means to the store.
    fileprivate init(_ error: DataKeyError) {
        switch error {
        case .cannotUnwrap: self = .cannotUnwrapDataKey
        case .missing, .alreadyExists, .locked, .failure: self = .dataKeyUnavailable
        }
    }
}
