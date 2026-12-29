import Afluent
import DependencyInjection
import Foundation
import MigraineLog

// In the Keychain for the reasons _KeychainPressureReportStore gives: it is health data, and the group is
// the one place both processes reach. Apart from the report, which the iPhone's next one replaces whole.
// Each entry is written as its user info, so it reads back as the iPhone receives it.
/// The record kept in the Keychain group the watch app shares with its widget extension.
struct _KeychainRecentLogStore: RecentLogStore {
    @ConstructorInjected(Container.watchTransferKeychain) private var keychain: SharedKeychain

    func keep(_ log: RecentLog) -> any AsynchronousUnitOfWork<Void> {
        let keychain = keychain
        return DeferredTask { try Self.write(log, to: keychain) }
    }

    func newest() -> any AsynchronousUnitOfWork<RecentLog> {
        let keychain = keychain
        return DeferredTask { try Self.read(from: keychain) }
    }

    /// Keeps `log` in `keychain`.
    private static func write(_ log: RecentLog, to keychain: SharedKeychain) throws(RecentLogStoreError) {
        do {
            try keychain.set(try PropertyListEncoder().encode(Item(log)), account: account)
        } catch {
            throw .cannotSave
        }
    }

    /// The record `keychain` holds: an empty one when no item was ever kept.
    private static func read(from keychain: SharedKeychain) throws(RecentLogStoreError) -> RecentLog {
        do {
            guard let bytes = try keychain.data(account: account) else { return RecentLog() }
            return try PropertyListDecoder().decode(Item.self, from: bytes).log
        } catch {
            throw .cannotRead
        }
    }
}

extension _KeychainRecentLogStore {
    /// The account the record is kept under.
    fileprivate static let account = "recentLog"

    /// The record as the item holds it.
    private struct Item: Codable {
        let entries: [[String: Data]]
        let unsaved: [String: Data]?

        init(_ log: RecentLog) {
            entries = log.entries.map(\.userInfo)
            unsaved = log.unsaved?.userInfo
        }

        /// The record.
        var log: RecentLog {
            get throws(MalformedUserInfo) {
                var log = RecentLog()
                for userInfo in entries {
                    log.entries.append(try MigraineEntry(userInfo: userInfo))
                }
                if let unsaved {
                    log.unsaved = try MigraineEntry(userInfo: unsaved)
                }
                return log
            }
        }
    }
}
