/// Why the pressure history couldn't keep or give back readings.
public enum PressureHistoryError: Error, Sendable, Hashable {
    /// The store couldn't be opened, so it can neither keep nor give back readings.
    case cannotOpenStore
    /// The readings couldn't be saved; the store holds none of them.
    case cannotSave
    /// The store couldn't be read.
    case cannotFetch
}
