/// Why the hunches couldn't be kept or given back.
public enum HunchStoreError: Error, Sendable, Hashable {
    /// The store's file couldn't be read, or doesn't hold what a store writes.
    case cannotOpenStore
    /// The hunches couldn't be sealed or written; the store holds what it held before.
    case cannotSave
    /// The store holds sealed hunches but no data key is kept, so they can't be opened; no new key
    /// is made over them. The store stays closed until the app is next launched, until
    /// ``HunchStore/holdsRecordsUnderMissingKeys()`` finds that a key shared since opens them, or
    /// until ``HunchStore/removeRecordsUnderMissingKeys()`` starts over.
    case missingDataKey
    /// A hunch is sealed under a key this device doesn't hold. The store stays closed as it does for
    /// ``missingDataKey``.
    case wrongDataKey
    /// The kept data key doesn't open with this device's key: the key, its envelope or this
    /// device's key was changed or lost. The store stays closed until the app is next launched.
    case cannotUnwrapDataKey
    /// The data key couldn't be read or made for now: the Keychain is locked until the device's
    /// first unlock, or failed. The next call tries again.
    case dataKeyUnavailable
    /// A kept hunch failed its integrity check: it was changed after it was sealed, or holds a
    /// layout this version doesn't read.
    case damagedHunch
    /// No kept hunch has the identifier of the one to remove: it was never kept, or was removed
    /// already.
    case hunchNotFound
}
