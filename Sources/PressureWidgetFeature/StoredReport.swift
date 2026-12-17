import WatchTransfer

/// What reading the shared store gave the complications: the newest report, none yet, or nothing
/// readable.
enum StoredReport: Equatable {
    /// The newest report the watch app kept.
    case report(PressureReport)
    /// The watch app hasn't kept a report yet.
    case none
    /// The store couldn't be read, as before the watch's first unlock after it starts.
    case unreadable
}
