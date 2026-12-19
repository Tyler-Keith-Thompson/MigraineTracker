import DependencyInjection
import Foundation
import Mockable
import os
import Synchronization

/// Where the sync keeps what it needs between launches: whether it is on, the account, where it
/// stands in iCloud and the records waiting to be kept, as bytes the sync alone reads.
@Mockable
public protocol SyncStateStore: Sendable {
    /// What was last written, or nil before the first write.
    ///
    /// - Throws: ``SyncStateStoreError/cannotRead`` when it can't be read.
    func read() throws(SyncStateStoreError) -> Data?

    /// Keeps `data` in place of what was written before.
    ///
    /// - Parameter data: What to keep.
    /// - Throws: ``SyncStateStoreError/cannotWrite`` when it can't be written; what was there
    ///   before stays.
    func write(_ data: Data) throws(SyncStateStoreError)
}

/// Why the sync's state couldn't be read or kept.
public enum SyncStateStoreError: Error, Sendable, Hashable {
    /// It couldn't be read: before the first unlock after a restart, say.
    case cannotRead
    /// It couldn't be written.
    case cannotWrite
}

// A Mutex rather than an actor: every call is a copy of the bytes under the lock, and the protocol
// is synchronous, which an actor isn't. A class, as a Mutex is noncopyable.
/// The sync's state in memory, gone with the process.
final class _SyncStateStore: SyncStateStore {
    private let data = Mutex<Data?>(nil)

    func read() throws(SyncStateStoreError) -> Data? {
        data.withLock { $0 }
    }

    func write(_ data: Data) throws(SyncStateStoreError) {
        self.data.withLock { $0 = data }
    }
}

// As the stores' files are: complete until the first unlock, so a background refresh after it can
// sync, kept out of backups, as iCloud already holds what it says, and written whole, atomically,
// so a write cut short leaves what was there before.
/// The sync's state in a file.
struct SyncStateFile: SyncStateStore {
    private static let logger = Logger(subsystem: "CloudSync", category: "SyncStateFile")

    let url: URL

    func read() throws(SyncStateStoreError) -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try Data(contentsOf: url)
        } catch {
            let error = error as NSError
            Self.logger.error("Reading the sync's state failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotRead
        }
    }

    func write(_ data: Data) throws(SyncStateStoreError) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            #if os(iOS) || os(watchOS) || os(tvOS) || os(visionOS)
                try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
                try data.write(to: url, options: .atomic)
            #endif
            var excluded = URLResourceValues()
            excluded.isExcludedFromBackup = true
            var url = url
            try url.setResourceValues(excluded)
        } catch {
            let error = error as NSError
            Self.logger.error("Writing the sync's state failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotWrite
        }
    }
}

extension Container {
    // Cached: the in-memory state lives as long as the app does.
    /// Where the sync keeps its state: in memory unless the app registers ``syncStateFile``.
    public static let syncStateStore = Factory(scope: .cached) { _SyncStateStore() as SyncStateStore }

    // Unique: each holds only its URL.
    /// The sync's state in the file at a URL.
    public static let syncStateFile = Factory { (url: URL) in SyncStateFile(url: url) as SyncStateStore }
}
