import Afluent
import DependencyInjection
import Foundation
import Mockable

/// The ``RecentLog``, kept where the Smart Stack's log button reads it: the watch app keeps each change,
/// and the widget extension reads it back, as the app does when it next launches.
@Mockable
public protocol RecentLogStore: Sendable {
    /// Keeps `log` in place of the one kept before, as work that runs when it is executed.
    ///
    /// - Parameter log: The record as it stands.
    /// - Returns: Work that keeps the record, and throws ``RecentLogStoreError/cannotSave`` when it
    ///   couldn't be written, or `CancellationError` when it was cancelled. The record kept before stays
    ///   when it throws the store's error.
    func keep(_ log: RecentLog) -> any AsynchronousUnitOfWork<Void>

    /// The record kept last, as work that runs when it is executed.
    ///
    /// - Returns: Work that yields the record, an empty one when none was ever kept, and throws
    ///   ``RecentLogStoreError/cannotRead`` when the kept one couldn't be read, or `CancellationError`
    ///   when it was cancelled.
    func newest() -> any AsynchronousUnitOfWork<RecentLog>
}

// An actor, as the pressure report's in-memory store is: its writes are few and nothing waits on them.
/// The record kept in memory, for as long as the store lives.
actor _RecentLogStore: RecentLogStore {
    /// The record kept last.
    private var kept = RecentLog()

    nonisolated func keep(_ log: RecentLog) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask { await self.write(log) }
    }

    nonisolated func newest() -> any AsynchronousUnitOfWork<RecentLog> {
        DeferredTask { await self.kept }
    }

    /// Keeps `log` in place of the one before.
    private func write(_ log: RecentLog) {
        kept = log
    }
}

extension Container {
    // Cached: the in-memory store holds the record, and a second one would miss what the first keeps.
    /// The record of what was logged lately, kept for the Smart Stack's log button: in memory, unless the
    /// app registers the Keychain store in its place.
    public static let recentLogStore = Factory(scope: .cached) { _RecentLogStore() as RecentLogStore }

    // Unique: the store holds nothing; the Keychain holds the record.
    /// The record kept in the Keychain group the watch app shares with its widget extension, which both
    /// register as ``recentLogStore``.
    ///
    /// The Keychain keeps it encrypted, on this device only, readable once the watch has been unlocked
    /// after starting.
    public static let recentLogKeychainStore = Factory { _KeychainRecentLogStore() as RecentLogStore }
}
