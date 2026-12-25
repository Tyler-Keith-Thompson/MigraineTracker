import Foundation
import os

// One file, read once and written whole, atomically, after each change, as the sharing record's is:
// the store holds at most 9,600 hours, some two megabytes, read back together and written when the
// watch sends some or a read finds some expired, so a database would buy nothing, and an atomic write cut short leaves the last
// one whole. Complete until the first unlock, as the other stores' files, so an hour that arrives in
// the background after it can be kept. Left out of backups: the key stays on this device, so a
// backup restored to another would hold hours no key opens.
/// Where the store keeps its sealed hours.
enum MovementHourStorage: Sendable {
    /// In memory, gone with the store.
    case inMemory
    /// In the file at a URL.
    case file(URL)

    private static let logger = Logger(subsystem: "WatchMovement", category: "MovementHourStorage")

    // A file that isn't what write(_:) writes will never read, and no person can put it right, so it
    // reads as empty and the next write replaces it. Rejected: failing every read of it, as the
    // sharing record does, which here would have every risk worked out again for good, as one whose
    // read may yet succeed is.
    /// The sealed hours the storage holds: none in memory, in a file not written yet or in one that
    /// is damaged.
    ///
    /// - Throws: ``MovementHourStoreError/cannotRead`` when the file can't be read for now.
    func read() throws(MovementHourStoreError) -> [SealedMovementHour] {
        guard case .file(let url) = self, FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            let error = error as NSError
            Self.logger.error("Reading the movement hours failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotRead
        }
        do {
            return try PropertyListDecoder().decode(MovementHourFile.self, from: data).hours
        } catch {
            Self.logger.error("The movement hours' file is damaged, so it is started again")
            return []
        }
    }

    /// Keeps `hours` in place of every hour kept; nothing for a store in memory.
    ///
    /// - Throws: ``MovementHourStoreError/cannotSave`` when the file can't be written; what was there
    ///   before stays.
    func write(_ hours: [SealedMovementHour]) throws(MovementHourStoreError) {
        guard case .file(let url) = self else { return }
        do {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let data = try encoder.encode(MovementHourFile(hours: hours))
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            let error = error as NSError
            Self.logger.error("Writing the movement hours failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
        // A failure is logged and the hours are kept all the same: a backup holding them opens
        // nowhere without the key.
        var file = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try file.setResourceValues(values)
        } catch {
            let error = error as NSError
            Self.logger.notice("Leaving the movement hours out of backups failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
        }
    }
}

/// The store's file: every hour, sealed, earliest first.
private struct MovementHourFile: Codable {
    var hours: [SealedMovementHour]
}
