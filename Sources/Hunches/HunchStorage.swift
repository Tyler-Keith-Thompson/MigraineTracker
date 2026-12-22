import Foundation
import os

// One file for every hunch, read once and written whole, atomically, after each change: a person
// writes a handful of hunches, and the sync reads them all, so a database's queries and migrations
// would buy nothing, and an atomic write cut short leaves the last one whole.
// Complete until the first unlock, as the other stores' files: a background refresh after it can
// sync, and the hunches inside are sealed besides. Left out of backups, as the data key stays on
// this device, so a backup restored to another would bring hunches no key opens; they travel
// through the app's own sync instead.
/// Where the store keeps its hunches.
enum HunchStorage: Sendable {
    /// In memory, gone with the store.
    case inMemory
    /// In the file at a URL.
    case file(URL)

    private static let logger = Logger(subsystem: "Hunches", category: "HunchStorage")

    /// The records the storage holds: none in memory, or in a file not written yet.
    ///
    /// - Throws: ``HunchStoreError/cannotOpenStore`` when the file can't be read or doesn't hold
    ///   what ``write(_:)`` writes.
    func read() throws(HunchStoreError) -> [SealedHunch] {
        guard case .file(let url) = self, FileManager.default.fileExists(atPath: url.path) else { return [] }
        do {
            return try PropertyListDecoder().decode(HunchFile.self, from: Data(contentsOf: url)).records
        } catch {
            let error = error as NSError
            Self.logger.error("Reading the hunches failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
    }

    /// Keeps `records` in place of every record kept; nothing for a store in memory, whose records
    /// its owner holds.
    ///
    /// - Throws: ``HunchStoreError/cannotSave`` when the file can't be written; what was there
    ///   before stays.
    func write(_ records: [SealedHunch]) throws(HunchStoreError) {
        guard case .file(let url) = self else { return }
        do {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let data = try encoder.encode(HunchFile(records: records))
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            let error = error as NSError
            Self.logger.error("Writing the hunches failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
        // A failure is logged and the hunches are kept all the same: the file's protection is the
        // default iOS gives, and a backup holding it opens nowhere without the key.
        var file = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try file.setResourceValues(values)
        } catch {
            let error = error as NSError
            Self.logger.notice("Leaving the hunches out of backups failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
        }
    }
}

/// The store's file: every record, sealed, in the order they were first kept.
private struct HunchFile: Codable {
    var records: [SealedHunch]
}
