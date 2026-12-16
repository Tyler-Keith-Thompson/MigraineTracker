import Foundation
import os

// The same protection and backup choices as PressureHistory's store, repeated here rather than
// shared (MigraineLogDataKeySource.swift says why).
// Complete Until First User Authentication: the files can't be read from the moment the phone
// starts until the person first unlocks it, and can be after, locked or not. `complete` would
// refuse a write while the phone is locked, and `completeUnlessOpen` lets a file opened before the
// lock stay open but no new one be opened, which SQLite does for its write-ahead log and shared
// memory, so a store reopened while locked would fail. The entries inside are sealed besides; this
// is defense in depth, for the hour bucket and the store's structure.
// A failure to set the class is logged and the store opens anyway: the class asked for is the one
// iOS gives an app's files when nothing says otherwise, so a failure leaves them as protected as
// before, and refusing to open would lose the log for nothing.
extension URL {
    private static let protectionLogger = Logger(subsystem: "MigraineLog", category: "FileProtection")

    /// The protection the store's directory and files get.
    private static let storeProtection = FileProtectionType.completeUntilFirstUserAuthentication

    /// The store's file and the two SQLite keeps beside it, its write-ahead log and shared memory.
    var storeFiles: [URL] {
        ["", "-wal", "-shm"].map { deletingLastPathComponent().appending(path: lastPathComponent + $0) }
    }

    /// Creates the store's directory if it isn't there, and gives it the store's protection, which
    /// the files SQLite makes in it then take.
    func protectDirectory() {
        let directory = deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.protectionKey: Self.storeProtection], ofItemAtPath: directory.path)
        } catch {
            let error = error as NSError
            Self.protectionLogger.notice("Protecting the store's directory failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
        }
    }

    /// Gives the store's file, and the SQLite files beside it, the store's protection.
    func protectStoreFiles() {
        for file in storeFiles where FileManager.default.fileExists(atPath: file.path) {
            do {
                try FileManager.default.setAttributes([.protectionKey: Self.storeProtection], ofItemAtPath: file.path)
            } catch {
                let error = error as NSError
                Self.protectionLogger.notice("Protecting a store file failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            }
        }
    }

    // Left out of backups: the data key is kept in the Keychain on this device only, so a backup
    // restored to another device brings the sealed entries without the key that opens them. That
    // store could never be read, and since it holds sealed entries no new key is made over it
    // (missingDataKey), so the log would stay shut for good. Entries move between devices through
    // the CloudKit private database (MT-20), not through backups.
    // Each file rather than the directory: the store sits in Application Support itself, beside
    // whatever else the app keeps there, which a flag on the directory would leave out too.
    // A failure is logged and the store opens anyway, as for the protection class.
    /// Leaves the store's file, and the SQLite files beside it, out of backups.
    func excludeStoreFilesFromBackup() {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        for var file in storeFiles where FileManager.default.fileExists(atPath: file.path) {
            do {
                try file.setResourceValues(values)
            } catch {
                let error = error as NSError
                Self.protectionLogger.notice(
                    "Leaving a store file out of backups failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)"
                )
            }
        }
    }
}
