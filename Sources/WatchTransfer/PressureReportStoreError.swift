/// Why the report kept for the watch's complications couldn't be read or kept.
public enum PressureReportStoreError: Error, Sendable, Hashable {
    /// The report couldn't be read: the Keychain refused it, as before the device's first unlock, or
    /// the item holds no report. The next call tries again.
    case cannotRead
    /// The report couldn't be written; the store holds the one it held before.
    case cannotSave
}
