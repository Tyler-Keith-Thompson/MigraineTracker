import BarometerService
import CoreData
import EnvelopeEncryption
import Foundation
import os
import SwiftData

// A store written before readings were sealed is rewritten whole into a new file, then put in the
// old one's place, rather than sealed in place: SQLite leaves a row's old bytes in free pages and
// in the write-ahead log, which SwiftData gives no way to wipe (no VACUUM, no secure_delete), so
// readings sealed in place would leave their plaintext behind on disk. A deleted file's contents
// go with it, as APFS discards the file's own key.
// Crash-safe in order, so that opening again after a crash anywhere finishes the job:
// 1. The sealed copy is written in full under a name of its own, while the old store stands, and
//    only then renamed to the copy's name, its main file last; so a copy under that name is always
//    complete, and an unfinished one is thrown away.
// 2. The old store's main file is renamed out of the way before it is destroyed, so the store's
//    name never holds a half-destroyed file, and what was set aside is destroyed on the next open
//    if a crash comes first.
// 3. The copy is renamed into the store's place, its main file last.
// A copy is put in place only when the store is gone (between 2 and 3); beside a store in the clear
// it may be stale, so the rewrite starts over, and beside a sealed store it is stale, as the store
// may have taken readings since. Any store or copy whose model can't be read stops the open
// (cannotOpenStore, tried again on the next call) and nothing is moved or destroyed, rather than
// being taken for one with no readings: before the first unlock, say, an unreadable store is still
// the person's history. A copy is renamed rather than moved by Core Data's replace, which rewrites
// the destination in place: the copy is written and closed through Core Data, which checkpoints
// its write-ahead log, so the main file holds all of it before any rename.
extension PressureHistoryModelActorHandle {
    private static let migrationLogger = Logger(subsystem: "PressureHistory", category: "PressureHistoryMigration")

    /// Rewrites the store at `url` sealed when it holds readings in the clear, and finishes a
    /// rewrite cut short.
    ///
    /// - Throws: ``PressureHistoryError/cannotOpenStore`` when a store can't be read, written or
    ///   moved, ``PressureHistoryError/dataKeyUnavailable`` when the data key can't be had, or
    ///   ``PressureHistoryError/cannotSave`` when a reading can't be sealed.
    func sealPlaintextReadings(at url: URL) throws(PressureHistoryError) {
        let copy = url.sealedCopy
        let unfinished = url.unfinishedCopy
        let setAside = url.setAside
        try unfinished.removeStore()
        try setAside.removeStore()
        switch try url.storeModel() {
        case .plaintext:
            try copy.removeStore()
            let readings = try url.plaintextReadings()
            let dataKey = try dataKeys.dataKey(sealedReadingsExist: false, for: .background)
            try unfinished.write(readings, sealedWith: dataKey)
            try unfinished.moveStore(to: copy)
            try url.discardStore(through: setAside)
            try copy.moveStore(to: url)
            Self.migrationLogger.info("Sealed a store written in the clear")
        case .missing:
            guard try copy.storeModel() == .sealed else { break }
            try url.discardStore(through: setAside)
            try copy.moveStore(to: url)
            Self.migrationLogger.notice("Finished sealing a store whose rewrite was cut short")
        case .sealed, .other:
            break
        }
        try copy.removeStore()
    }
}

/// Which model wrote a store.
private enum StoreModel {
    /// No store is there.
    case missing
    /// The model before readings were sealed.
    case plaintext
    /// This version's sealed model.
    case sealed
    /// Some other model.
    case other
}

extension URL {
    private static let logger = Logger(subsystem: "PressureHistory", category: "PressureHistoryMigration")

    /// Where a store's sealed copy is renamed to once it is complete, before it takes the store's place.
    fileprivate var sealedCopy: URL {
        deletingLastPathComponent().appending(path: lastPathComponent + "-sealing")
    }

    /// Where a store's sealed copy is written, until it is complete.
    fileprivate var unfinishedCopy: URL {
        deletingLastPathComponent().appending(path: lastPathComponent + "-sealing-unfinished")
    }

    /// Where a store in the clear is moved to be destroyed, once its sealed copy is complete.
    fileprivate var setAside: URL {
        deletingLastPathComponent().appending(path: lastPathComponent + "-discarded")
    }

    /// The store's file and the two SQLite keeps beside it, its write-ahead log and shared memory.
    var storeFiles: [URL] {
        ["", "-wal", "-shm"].map { deletingLastPathComponent().appending(path: lastPathComponent + $0) }
    }

    /// Which model wrote the store in this file.
    ///
    /// - Throws: ``PressureHistoryError/cannotOpenStore`` when there is a file but its model can't
    ///   be read.
    fileprivate func storeModel() throws(PressureHistoryError) -> StoreModel {
        guard FileManager.default.fileExists(atPath: path) else { return .missing }
        let metadata: [String: Any]
        do {
            metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: self)
        } catch {
            let error = error as NSError
            Self.logger.error("Reading a store's model failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
        let entities = metadata[NSStoreModelVersionHashesKey] as? [String: Any] ?? [:]
        if entities["StoredPressureReading"] != nil { return .plaintext }
        if entities["SealedPressureReading"] != nil { return .sealed }
        return .other
    }

    /// The readings the store in this file keeps in the clear.
    fileprivate func plaintextReadings() throws(PressureHistoryError) -> [PressureReading] {
        do {
            let container = try ModelContainer.opened(for: [PlaintextPressureHistory.StoredPressureReading.self], configuration: .file(self))
            return try ModelContext(container)
                .fetch(FetchDescriptor<PlaintextPressureHistory.StoredPressureReading>())
                .compactMap(PressureReading.init)
        } catch {
            let error = error as NSError
            Self.logger.error("Reading a store written in the clear failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
    }

    // Through Core Data rather than a SwiftData container: `remove` closes the store's SQLite
    // connection before it returns, and closing the last connection checkpoints the write-ahead log
    // into the main file. A SwiftData container closes on a schedule of its own after it goes, so
    // its readings could still be only in the log when the files are renamed, and a crash between
    // those renames would leave that log where the next open throws it away (MT-44). SwiftData
    // opens the store this writes as its own: the model is made from the same class.
    /// Writes a new store in this file holding `readings`, sealed under `dataKey`, closed and with
    /// every reading in its main file when this returns.
    fileprivate func write(_ readings: [PressureReading], sealedWith dataKey: DataKey) throws(PressureHistoryError) {
        let sealed = try readings.map { reading throws(PressureHistoryError) in
            try SealedRecord(SealedPressureReading(reading, sealedWith: dataKey))
        }
        do {
            try ModelContainer.opening.withLock { _ in
                // `makeManagedObjectModel` returns nil only for a class that isn't a SwiftData model,
                // and each of the sealed models is one, by its @Model. All of them, so SwiftData
                // opens the copy with no migration.
                let model = NSManagedObjectModel.makeManagedObjectModel(for: PressureHistoryStorage.sealedModels)!
                try FileManager.default.createDirectory(at: deletingLastPathComponent(), withIntermediateDirectories: true)
                let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
                let store = try coordinator.addPersistentStore(type: .sqlite, at: self)
                let context = NSManagedObjectContext(.privateQueue)
                context.persistentStoreCoordinator = coordinator
                try context.performAndWait {
                    for reading in sealed {
                        reading.insert(into: context)
                    }
                    try context.save()
                }
                try coordinator.remove(store)
            }
        } catch {
            let error = error as NSError
            Self.logger.error("Writing a sealed store failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
    }

    // Core Data's own call first rather than only removing the files: it empties the store under
    // any connection SQLite still has to it and checkpoints or drops its write-ahead log, where an
    // unlinked file would live on behind an open connection. The files are then removed too, since
    // destroying leaves the store's file empty rather than gone.
    /// Removes the store in this file, if there is one, with its write-ahead log and shared memory.
    fileprivate func removeStore() throws(PressureHistoryError) {
        guard storeFiles.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) else { return }
        do {
            try NSPersistentStoreCoordinator(managedObjectModel: NSManagedObjectModel())
                .destroyPersistentStore(at: self, type: .sqlite)
            for file in storeFiles where FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.removeItem(at: file)
            }
        } catch {
            let error = error as NSError
            Self.logger.error("Removing a store failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
    }

    // Renames, which are atomic one file at a time; the main file goes last, so the store shows up
    // under its new name only once its write-ahead log and shared memory are there too.
    /// Renames the store in this file to `destination`, which holds no store.
    fileprivate func moveStore(to destination: URL) throws(PressureHistoryError) {
        do {
            for (file, moved) in zip(storeFiles, destination.storeFiles).reversed()
            where FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.moveItem(at: file, to: moved)
            }
        } catch {
            let error = error as NSError
            Self.logger.error("Moving a store failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
    }

    // The main file is renamed first, so from then on no store is in this file's place, then the
    // rest goes with it; the set-aside store is destroyed only once nothing of it is left here.
    /// Removes the store in this file by moving it to `setAside`, which holds no store, then
    /// removing it there.
    fileprivate func discardStore(through setAside: URL) throws(PressureHistoryError) {
        do {
            for (file, moved) in zip(storeFiles, setAside.storeFiles)
            where FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.moveItem(at: file, to: moved)
            }
        } catch {
            let error = error as NSError
            Self.logger.error("Setting a store aside failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
        try setAside.removeStore()
    }
}

// A plain value rather than the model object itself: the record crosses into Core Data's own queue
// in `performAndWait`, and a SwiftData model isn't Sendable.
/// The stored fields of one sealed reading.
private struct SealedRecord: Sendable {
    let hour: Int
    let keyIdentifier: Data
    let sealed: Data

    init(_ reading: SealedPressureReading) {
        hour = reading.hour
        keyIdentifier = reading.keyIdentifier
        sealed = reading.sealed
    }

    /// Inserts a record holding these fields into `context`, a Core Data context over the sealed
    /// model's store.
    func insert(into context: NSManagedObjectContext) {
        let record = NSEntityDescription.insertNewObject(forEntityName: String(describing: SealedPressureReading.self), into: context)
        record.setValue(hour, forKey: "hour")
        record.setValue(keyIdentifier, forKey: "keyIdentifier")
        record.setValue(sealed, forKey: "sealed")
    }
}
