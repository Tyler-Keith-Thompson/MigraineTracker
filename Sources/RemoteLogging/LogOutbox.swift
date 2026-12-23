import Foundation

/// The log entries waiting to be sent, oldest first: at most ``capacity``, none older than
/// ``maximumAge``.
package struct LogOutbox: Sendable, Equatable {
    /// The most entries kept; past it the oldest are dropped.
    package static let capacity = 1_000
    /// How long an entry is kept; an older one is dropped.
    package static let maximumAge: TimeInterval = 24 * 60 * 60

    /// The entries waiting, oldest first.
    package private(set) var entries: [RemoteLogEntry]

    /// An outbox holding nothing.
    package init() {
        entries = []
    }

    /// The outbox with `newEntries` after what it holds, less every entry made more than a day before
    /// `now` and, past 1,000, the oldest.
    ///
    /// - Parameters:
    ///   - newEntries: Entries to send, oldest first, each made after those already held.
    ///   - now: The time now, which an entry's age is measured from.
    /// - Returns: The outbox holding the newest 1,000 entries of the day before `now`.
    /// - Complexity: O(*n*), where *n* is the number of entries held and added.
    package func appending(_ newEntries: [RemoteLogEntry], now: Date) -> LogOutbox {
        let oldestKept = now.addingTimeInterval(-Self.maximumAge)
        var outbox = self
        let recent = (entries + newEntries).filter { $0.time >= oldestKept }
        outbox.entries = Array(recent.suffix(Self.capacity))
        return outbox
    }

    // An outbox emptied while those entries were sent starts with them no longer, and stays empty.
    /// The outbox without `sent`, the entries it began with when they were sent.
    ///
    /// - Parameter sent: Entries sent, as the outbox held them first.
    /// - Returns: The outbox without them, or the outbox as it is when it no longer begins with them.
    /// - Complexity: O(*m*), where *m* is the number of entries sent.
    package func removing(sent: [RemoteLogEntry]) -> LogOutbox {
        guard entries.starts(with: sent) else {
            return self
        }
        var outbox = self
        outbox.entries.removeFirst(sent.count)
        return outbox
    }
}
