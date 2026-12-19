/// Why the migraine log couldn't keep or give back entries.
public enum MigraineLogError: Error, Sendable, Hashable {
    /// The store couldn't be opened, so it can neither keep nor give back entries.
    case cannotOpenStore
    /// The entry couldn't be saved; the store doesn't hold it.
    case cannotSave
    /// The store couldn't be read.
    case cannotFetch
    /// The store holds sealed entries but no data key is kept, so they can't be opened; no new key
    /// is made over them. The store stays closed until the app is next launched, until
    /// ``MigraineLogStore/holdsRecordsUnderMissingKeys()`` finds that a key shared since opens them,
    /// or until ``MigraineLogStore/removeRecordsUnderMissingKeys()`` starts over.
    case missingDataKey
    /// The store's entries were sealed under another key than the one kept. The store stays closed
    /// as it does for ``missingDataKey``.
    case wrongDataKey
    /// The kept data key doesn't open with this device's key: the key, its envelope or this
    /// device's key was changed or lost. The store stays closed until the app is next launched.
    case cannotUnwrapDataKey
    /// The data key couldn't be read or made for now: the Keychain is locked until the device's
    /// first unlock, or failed. The next call tries again.
    case dataKeyUnavailable
    /// A kept entry failed its integrity check: it was changed after it was sealed.
    case damagedEntry
    /// No kept entry has the identifier of the one to remove, among those that started in the same
    /// hour as it: it was never kept, was removed already, or was passed with another start.
    case entryNotFound
}
