import Foundation
import os

// One file, read once and written whole, atomically, after each change, as the hunches' is: the
// record holds at most 5,200 items, each read back together, so a database would buy nothing, and an
// atomic write cut short leaves the last one whole. Complete until the first unlock, as the other
// stores' files, so a send in the background after it can record. Left out of backups: the key
// stays on this device, so a backup restored to another would hold items no key opens, and the
// record is this device's alone.
/// Where the store keeps its sealed items.
enum SharingRecordStorage: Sendable {
    /// In memory, gone with the store.
    case inMemory
    /// In the file at a URL.
    case file(URL)

    private static let logger = Logger(subsystem: "SharingRecord", category: "SharingRecordStorage")

    /// The sealed items the storage holds: none in memory, or in a file not written yet.
    ///
    /// - Throws: ``SharingRecordError/cannotRead`` when the file can't be read or doesn't hold what
    ///   ``write(_:)`` writes.
    func read() throws(SharingRecordError) -> [SealedSharedItem] {
        guard case .file(let url) = self, FileManager.default.fileExists(atPath: url.path) else { return [] }
        do {
            return try PropertyListDecoder().decode(SharingRecordFile.self, from: Data(contentsOf: url)).items
        } catch {
            let error = error as NSError
            Self.logger.error("Reading the sharing record failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotRead
        }
    }

    /// Keeps `items` in place of every item kept; nothing for a store in memory.
    ///
    /// - Throws: ``SharingRecordError/cannotSave`` when the file can't be written; what was there
    ///   before stays.
    func write(_ items: [SealedSharedItem]) throws(SharingRecordError) {
        guard case .file(let url) = self else { return }
        do {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let data = try encoder.encode(SharingRecordFile(items: items))
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            let error = error as NSError
            Self.logger.error("Writing the sharing record failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
        // A failure is logged and the items are kept all the same: a backup holding them opens
        // nowhere without the key.
        var file = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try file.setResourceValues(values)
        } catch {
            let error = error as NSError
            Self.logger.notice("Leaving the sharing record out of backups failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
        }
    }

    /// Removes the file, if there is one.
    ///
    /// - Throws: ``SharingRecordError/cannotSave`` when it is there and can't be removed.
    func remove() throws(SharingRecordError) {
        guard case .file(let url) = self, FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            let error = error as NSError
            Self.logger.error("Deleting the sharing record failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }
}

/// The store's file: every item, sealed, in the order recorded.
private struct SharingRecordFile: Codable {
    var items: [SealedSharedItem]
}
