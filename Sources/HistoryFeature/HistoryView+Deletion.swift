import Afluent
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import os

// Its own file, so the screen's stays short; the screen alone uses it.
extension HistoryView {
    /// Where deleting a migraine stands.
    enum Deletion: Hashable {
        nonisolated private static let logger = Logger(subsystem: "HistoryFeature", category: "HistoryView.Deletion")

        /// Nothing being deleted; the Delete buttons are on.
        case idle
        /// The entry is being removed; the Delete buttons are off.
        case deleting(MigraineEntry)
        /// The entry was removed; the log says so where its row was.
        case deleted(MigraineEntry)
        /// The last entry the person confirmed couldn't be removed; its row says so, naming its kind.
        case failed(MigraineEntry)

        /// The entry just removed, or nil while the log says nothing of one.
        var deleted: MigraineEntry? {
            if case .deleted(let entry) = self { entry } else { nil }
        }

        /// The entry that couldn't be removed, or nil while none failed.
        var failed: MigraineEntry? {
            if case .failed(let entry) = self { entry } else { nil }
        }

        /// What the log, its row on History and VoiceOver say once an entry couldn't be removed, or nil
        /// while none failed.
        var failureWords: String? {
            failed.map { "That \($0.kind.name) wasn't deleted. Try again." }
        }

        /// What the log and VoiceOver say once an entry was removed, or couldn't be: "Migraine of
        /// Tuesday, December 15, 2026 at 3:00 PM deleted"; nil while nothing ended.
        func words(_ dates: EntryDateStyles) -> String? {
            deleted.map { "\($0.kind.title) of \(dates.dayAndTime($0.start)) deleted" } ?? failureWords
        }

        /// Whether an entry is being removed.
        var isDeleting: Bool {
            if case .deleting = self { true } else { false }
        }

        // The removal runs in a task of its own rather than in the screen's: going to another screen
        // mid-removal cancels the screen's task, which would cancel the removal the person confirmed.
        // Only what the screen shows after it belongs to the screen. An entry the log no longer holds is
        // what the person asked for, so it counts as deleted. A migraine just added stays in the record
        // of those not kept until the log no longer holds it, so no catch-up copies it to Health
        // meanwhile; once the deletion ends, either way, no Undo is offered for it any more, so one
        // the log couldn't remove is kept, and copied to Health by the job that takes it out of the
        // record. One that was never in the record is in Health already, and that job writes nothing.
        /// The work of removing `entry` from `log`, started now and not cancelled with the screen, ending
        /// in where the deletion stands after it. Once removed, the entry is taken out of the record of
        /// migraines not kept and removed from `health` too, on `queue` after any earlier write there,
        /// which the deletion doesn't wait for (``HealthSync``). One the log couldn't remove stays in the log, and if
        /// that record holds it, it is kept and copied to Health with ``HealthSync/save(_:to:records:on:)``.
        static func removing(
            _ entry: MigraineEntry,
            from log: MigraineLogStore,
            health: HealthService,
            records: HealthSyncRecords,
            queue: SerialTaskQueue
        ) -> Task<Deletion, Never> {
            Task {
                do {
                    try await log.remove(entry).execute()
                    records.unkept.remove(entry)
                    HealthSync.delete(entry, from: health, removals: records.removals, on: queue)
                    return .deleted(entry)
                } catch MigraineLogError.entryNotFound {
                    logger.notice("The migraine to delete was no longer in the log")
                    records.unkept.remove(entry)
                    HealthSync.delete(entry, from: health, removals: records.removals, on: queue)
                    return .deleted(entry)
                } catch let error as MigraineLogError {
                    // Payload-free, so it names the failure and carries nothing the person recorded.
                    logger.error("Deleting a migraine failed: \(String(describing: error), privacy: .public)")
                    HealthSync.save(entry, to: health, records: records, on: queue)
                    return .failed(entry)
                } catch {
                    // The store throws nothing else, but an error of unknown shape could carry a value.
                    logger.error("Deleting a migraine failed: \(String(describing: error), privacy: .private)")
                    HealthSync.save(entry, to: health, records: records, on: queue)
                    return .failed(entry)
                }
            }
        }
    }
}

// Here rather than in the screen's file, so that one stays short; the screen alone uses it.
extension MigraineLogState {
    /// Whether `entry` is the migraine being saved, whose Delete is off until the save ends.
    func isSaving(_ entry: MigraineEntry) -> Bool {
        if case .saving(let saving) = self { saving.id == entry.id } else { false }
    }
}
