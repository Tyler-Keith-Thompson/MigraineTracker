import Afluent
import DependencyInjection
import Foundation
import Mockable

// Why the iPhone keeps these apart from its migraine log: a migraine the person deleted in History
// is gone from the log, so the log can't tell a copy the watch sends again from a new migraine, and
// would bring the deleted one back. The identifiers are random UUIDs and carry nothing the person
// recorded, so they are kept as they are, not sealed as the log's entries are.
// A store of its own rather than a mark in the migraine log: the log's entries are sealed and synced,
// and a deleted entry leaves nothing behind there to mark.
/// The identifier of every migraine the iPhone has received from the watch and kept, so one that
/// arrives again is never kept twice, even after the person deleted it.
@Mockable
public protocol ReceivedMigraineIDs: Sendable {
    /// Whether `id` was inserted, as work that runs when it is executed.
    ///
    /// - Parameter id: A migraine's identifier.
    /// - Returns: Work that yields whether the identifier was inserted, and throws
    ///   ``ReceivedMigraineIDsError/cannotRead`` when the identifiers couldn't be read, or
    ///   `CancellationError` when it was cancelled.
    func contains(_ id: UUID) -> any AsynchronousUnitOfWork<Bool>

    /// Keeps `id`, as work that runs when it is executed. One inserted already stays as it is.
    ///
    /// - Parameter id: The identifier of a migraine the iPhone kept.
    /// - Returns: Work that keeps the identifier, and throws ``ReceivedMigraineIDsError/cannotRead``
    ///   when the identifiers couldn't be read, ``ReceivedMigraineIDsError/cannotSave`` when they
    ///   couldn't be written, or `CancellationError` when it was cancelled. Nothing is kept when it
    ///   throws one of the store's errors.
    func insert(_ id: UUID) -> any AsynchronousUnitOfWork<Void>
}

// An actor: the set is loaded once, on first use, and every read and insert after works on it; the
// receiver calls one at a time, so the hops cost nothing that matters. Switch to a Mutex only if
// something calls it in a hot loop.
// The file is the identifiers' bytes, 16 each, end to end: a few bytes a migraine, read whole.
// Written whole too, atomically, so a write cut short leaves the last one whole.
actor _ReceivedMigraineIDs: ReceivedMigraineIDs {
    /// Where the identifiers are kept.
    enum Storage: Sendable {
        /// In memory, for as long as the store lives.
        case inMemory
        /// In the file at a URL, protected until the device's first unlock.
        case file(URL)
    }

    private let storage: Storage
    /// The identifiers, once read.
    private var ids: Set<UUID>?

    /// A store kept in `storage`; nothing is read until the first call.
    init(_ storage: Storage) {
        self.storage = storage
    }

    nonisolated func contains(_ id: UUID) -> any AsynchronousUnitOfWork<Bool> {
        DeferredTask { try await self.loaded().contains(id) }
    }

    nonisolated func insert(_ id: UUID) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask { try await self.keep(id) }
    }

    /// The identifiers kept, read from the storage the first time.
    private func loaded() throws(ReceivedMigraineIDsError) -> Set<UUID> {
        if let ids { return ids }
        let read = try storage.read()
        ids = read
        return read
    }

    // Written before it is held, so a failed write leaves the set as the file has it.
    /// Keeps `id` in the storage and in memory.
    private func keep(_ id: UUID) throws(ReceivedMigraineIDsError) {
        var ids = try loaded()
        guard ids.insert(id).inserted else { return }
        try storage.write(ids)
        self.ids = ids
    }
}

extension _ReceivedMigraineIDs.Storage {
    // Bytes past the last whole identifier come only from a damaged file; the whole ones before them
    // are kept rather than refusing every later read, which would stop every receipt for good.
    /// The identifiers kept in the storage: none when the file doesn't exist yet.
    fileprivate func read() throws(ReceivedMigraineIDsError) -> Set<UUID> {
        guard case .file(let url) = self, FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw .cannotRead
        }
        let starts = stride(from: data.startIndex, through: data.endIndex - 16, by: 16)
        return Set(starts.compactMap { UUID(bytes: data[$0 ..< $0 + 16]) })
    }

    /// Replaces the identifiers kept in the storage with `ids`.
    fileprivate func write(_ ids: Set<UUID>) throws(ReceivedMigraineIDsError) {
        guard case .file(let url) = self else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(ids.flatMap(\.bytes)).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            throw .cannotSave
        }
    }
}

extension Container {
    // Cached: the store holds the set it read, and a second one over the same identifiers would miss
    // what the first inserts.
    /// The identifiers of the migraines the iPhone received from the watch: kept in memory, unless the
    /// app registers the file store in its place.
    public static let receivedMigraineIDs = Factory(scope: .cached) {
        _ReceivedMigraineIDs(.inMemory) as ReceivedMigraineIDs
    }

    // Cached for each URL, for the reason the store above gives.
    /// The identifiers kept in the file at a URL, which the app registers as ``receivedMigraineIDs``;
    /// every resolution with the same URL gets the same store.
    ///
    /// The file, and the directories above it, are made when they don't exist, and the file is
    /// protected until the device's first unlock.
    public static let receivedMigraineIDsFile = Factory(scope: .cached) { (url: URL) in
        _ReceivedMigraineIDs(.file(url)) as ReceivedMigraineIDs
    }
}
