/// Why the hours of movement couldn't be read or kept.
public enum MovementHourStoreError: Error, Sendable, Hashable {
    /// The hours' file couldn't be read for now, as before the device's first unlock.
    case cannotRead
    /// The hours couldn't be sealed or written; they stay in memory for the next call, and the file
    /// holds what it held before.
    case cannotSave
    /// The data key couldn't be read or made for now: the Keychain is locked until the device's
    /// first unlock, failed, or another device's key is still being looked for. The next call tries
    /// again.
    case dataKeyUnavailable
}
