/// Why the pressure history couldn't keep or give back readings.
public enum PressureHistoryError: Error, Sendable, Hashable {
    /// The store couldn't be opened, so it can neither keep nor give back readings.
    case cannotOpenStore
    /// The readings couldn't be saved; the store holds none of them.
    case cannotSave
    /// The store couldn't be read.
    case cannotFetch
    /// The store holds sealed readings but no data key is kept, so they can't be opened; no new key
    /// is made over them. The store stays closed until the app is next launched.
    case missingDataKey
    /// The store's readings were sealed under another key than the one kept. The store stays
    /// closed until the app is next launched.
    case wrongDataKey
    /// The kept data key doesn't open with this device's key: the key, its envelope or this
    /// device's key was changed or lost. The store stays closed until the app is next launched.
    case cannotUnwrapDataKey
    /// The data key couldn't be read or made for now: the Keychain is locked until the device's
    /// first unlock, or failed. The next call tries again.
    case dataKeyUnavailable
    /// A kept reading failed its integrity check: it was changed after it was sealed.
    case damagedReading
}
