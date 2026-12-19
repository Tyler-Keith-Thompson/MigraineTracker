import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import os

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a MigraineModelStoreError or, once cancelled, CancellationError.
/// The models the risk service fitted, one for each kind of pain, kept sealed between launches: a
/// fitted model is health data, as it is learned from the person's own entries (MT-35).
@Mockable
public protocol MigraineModelStore: Sendable {
    /// Each kind's model kept, none when no model is, as work that runs when it is executed.
    ///
    /// A store an earlier version kept, of one model, gives it as the migraine's
    /// (``/MigraineLog/PainKind/migraine``), its alert record and all.
    ///
    /// - Returns: Work that yields the models, and throws ``MigraineModelStoreError/cannotRead`` when
    ///   the file couldn't be read, ``MigraineModelStoreError/wrongDataKey`` when the models were
    ///   sealed under another key, ``MigraineModelStoreError/damaged`` when they were changed after
    ///   they were sealed or aren't models this version reads, the data key's errors when the key
    ///   couldn't be had, or `CancellationError` when it was cancelled.
    func models() -> any AsynchronousUnitOfWork<[PainKind.Category: StoredMigraineModel]>

    /// Keeps `models` in place of every one kept, as work that runs when it is executed; a kind kept
    /// before and not in `models` is kept no more.
    ///
    /// - Parameter models: Each kind's model.
    /// - Returns: Work that keeps them, and throws ``MigraineModelStoreError/cannotSave`` when they
    ///   couldn't be sealed or written, the data key's errors when the key couldn't be had, or
    ///   `CancellationError` when it was cancelled. The ones kept before stay when it throws one of
    ///   the store's errors.
    func keep(_ models: [PainKind.Category: StoredMigraineModel]) -> any AsynchronousUnitOfWork<Void>
}

// An actor: a read and a write of the one file mustn't interleave, and the service calls one at a
// time, so the hops cost nothing that matters.
// The file is the data key's identifier (16 bytes) and the models sealed under it: AES-256-GCM over
// their JSON (StoredMigraineModels), bound to a label, so another record sealed under the same key
// won't open as models. Written whole and atomically, so a write cut short leaves the last one
// whole. A model is a few hundred bytes, a person logs a few kinds, and the file is read once a
// launch and written at most once an hour and once per risk, so JSON costs nothing that matters and
// keeps the format readable once opened. One file for every kind rather than one each: the service
// reads and keeps them all at each risk, and one file is one read and one atomic write.
actor _MigraineModelStore: MigraineModelStore {
    /// Where the models are kept.
    enum Storage: Sendable {
        /// In memory, for as long as the store lives.
        case inMemory
        /// In the file at a URL, protected until the device's first unlock and left out of backups.
        case file(URL)
    }

    private static let logger = Logger(subsystem: "MigraineRiskService", category: "MigraineModelStore")

    private let storage: Storage
    private let dataKeys: any MigraineModelDataKeySource
    /// The sealed file's bytes, for a store kept in memory.
    private var memory: Data?

    /// A store kept in `storage`, sealed under the key `dataKeys` gives; nothing is read until the
    /// first call.
    init(_ storage: Storage, dataKeys: some MigraineModelDataKeySource) {
        self.storage = storage
        self.dataKeys = dataKeys
    }

    nonisolated func models() -> any AsynchronousUnitOfWork<[PainKind.Category: StoredMigraineModel]> {
        DeferredTask { try await self.read() }
    }

    nonisolated func keep(_ models: [PainKind.Category: StoredMigraineModel]) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask { try await self.write(models) }
    }

    /// The models the storage holds, opened.
    private func read() throws(MigraineModelStoreError) -> [PainKind.Category: StoredMigraineModel] {
        guard let bytes = try sealedBytes() else { return [:] }
        let current = try dataKeys.dataKey(sealedModelExists: true)
        guard bytes.count > Self.identifierLength else { throw .damaged }
        // Sealed under the current key, or under another held one: the file was written before
        // another of the person's devices shared a key that became the current one.
        let identifier = Data(bytes.prefix(Self.identifierLength))
        let key = identifier == current.identifier ? current : try dataKeys.dataKey(identifiedBy: identifier)
        do {
            let message = try key.open(bytes.dropFirst(Self.identifierLength), authenticating: Self.authenticatedData)
            return try JSONDecoder().decode(StoredMigraineModels.self, from: message).models
        } catch {
            throw .damaged
        }
    }

    /// Seals `models` and puts them in the storage.
    private func write(_ models: [PainKind.Category: StoredMigraineModel]) throws(MigraineModelStoreError) {
        let key = try dataKeys.dataKey(sealedModelExists: try sealedBytes() != nil)
        let bytes: Data
        do {
            bytes = try key.identifier + key.seal(JSONEncoder().encode(StoredMigraineModels(models)), authenticating: Self.authenticatedData)
        } catch {
            throw .cannotSave
        }
        switch storage {
        case .inMemory:
            memory = bytes
        case .file(let url):
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                throw .cannotSave
            }
            url.excludeFromBackup()
        }
    }

    /// The sealed bytes the storage holds, or `nil` when it holds none.
    private func sealedBytes() throws(MigraineModelStoreError) -> Data? {
        switch storage {
        case .inMemory:
            return memory
        case .file(let url):
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            do {
                return try Data(contentsOf: url)
            } catch {
                throw .cannotRead
            }
        }
    }

    /// The length of a data key's identifier, which the file begins with.
    private static let identifierLength = 16
    // The label an earlier version sealed its one model under, so its file opens.
    /// What the models are sealed bound to.
    private static let authenticatedData = Data("MigraineRiskService stored model".utf8)
}

extension URL {
    private static let backupLogger = Logger(subsystem: "MigraineRiskService", category: "MigraineModelStore")

    // Left out of backups as the history and the log are: the data key stays on this device, so a
    // backup restored to another would bring a model no key opens. A model is refitted from the
    // history anyway. A failure is logged, and the model is kept all the same.
    /// Leaves the file out of backups.
    fileprivate func excludeFromBackup() {
        var file = self
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try file.setResourceValues(values)
        } catch {
            let error = error as NSError
            Self.backupLogger.notice("Leaving the model out of backups failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
        }
    }
}

extension Container {
    // Cached: the store in memory holds the models, and a second one would hold others.
    /// The store the risk service keeps its models in: in memory, under a key made with it, unless the
    /// app registers the file store in its place.
    public static let migraineModelStore = Factory(scope: .cached) {
        _MigraineModelStore(.inMemory, dataKeys: EphemeralDataKey()) as MigraineModelStore
    }

    // Cached for each URL: two stores over one file could interleave their writes.
    /// The models kept in the file at a URL, which the app registers as ``migraineModelStore``; every
    /// resolution with the same URL gets the same store.
    ///
    /// It is sealed under the data key ``/EnvelopeEncryption/DataKeyStore`` keeps
    /// (`Container.dataKeyStore`), the one the history and the migraine log are sealed under, made
    /// the first time when none is kept and no model is. The file, and the directories above it, are
    /// made when they don't exist, and the file is protected until the device's first unlock and left
    /// out of backups.
    public static let migraineModelFileStore = Factory(scope: .cached) { (url: URL) in
        _MigraineModelStore(.file(url), dataKeys: KeychainDataKey()) as MigraineModelStore
    }
}
