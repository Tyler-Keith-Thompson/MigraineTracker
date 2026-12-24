/// Why the record of what was shared couldn't be read, kept or deleted.
public enum SharingRecordError: Error, Sendable, Hashable {
    /// The record's file couldn't be read, or doesn't hold what the store writes.
    case cannotRead
    /// The record couldn't be sealed or written; what was recorded stays in memory for the next
    /// call, and the file holds what it held before.
    case cannotSave
    /// The data key couldn't be read or made for now: the Keychain is locked until the device's
    /// first unlock, failed, or another device's key is still being looked for. The next call tries
    /// again.
    case dataKeyUnavailable
}
