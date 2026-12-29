/// Why the record of what was logged lately couldn't be read or kept for the watch's Smart Stack.
public enum RecentLogStoreError: Error, Sendable, Hashable {
    /// The record couldn't be read: the Keychain refused it, as before the device's first unlock, or the
    /// item holds no record. The next call tries again.
    case cannotRead
    /// The record couldn't be written; the store holds the one it held before.
    case cannotSave
}
