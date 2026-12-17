/// Why the identifiers of the migraines received from the watch couldn't be read or kept.
public enum ReceivedMigraineIDsError: Error, Sendable, Hashable {
    /// The identifiers couldn't be read: the file is there but couldn't be opened, as before the
    /// device's first unlock. The next call tries again.
    case cannotRead
    /// The identifiers couldn't be written; the store doesn't hold the new one.
    case cannotSave
}
