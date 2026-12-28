import Afluent
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Observation
import Synchronization

// What failed apart from where trying it again stands, as a save and a removal each go through every
// standing, so no pair of the two is one that can't be.
/// An entry whose save or removal failed with no screen left showing that, and where trying it again
/// stands.
public struct LostMigraine: Identifiable, Hashable, Sendable {
    /// What the person asked of the log, which it didn't do.
    public enum Change: Hashable, Sendable {
        /// Saving the entry: the log doesn't hold it.
        case save
        /// Removing the entry, by Undo or in the log: the log still holds it.
        case removal
    }

    /// Where making the change again stands.
    public enum Standing: Hashable, Sendable {
        /// It failed, and hasn't been tried again.
        case failed
        /// It is being tried again.
        case tryingAgain
        /// It was tried again and failed again.
        case failedAgain
        /// It was tried again and is made.
        case done
    }

    /// The entry, as the person logged it or as they changed it since.
    public let entry: MigraineEntry
    /// What failed.
    public let change: Change
    /// Where trying it again stands.
    public let standing: Standing

    /// The entry's identifier.
    public var id: MigraineEntry.ID { entry.id }
}

// Leaving a screen mid-save keeps the person in the app, so the app itself says what was lost, over
// whichever screen shows. Rejected: a notification, which the person may never have allowed. In
// memory alone: the app says so at once, and a log that can't be written is often one whose store
// can't be opened, where another file would fare no better.
// A class behind a Mutex rather than on the main actor, so Container makes it and tests read it from
// anywhere. The app changes it on the main actor alone, as SwiftUI's views read it there: a change made
// elsewhere tells them of it off the main actor, in the middle of an update. The observation is by
// hand in `entries` and `changeCount`, as the macro makes only stored variables observable, which a
// Sendable class can't have.
/// The entries whose save or removal failed once no screen showed it: ``MigraineLogState/abandon(health:records:lost:queue:)``
/// puts each one in, and the app's first view shows them until the change is made or each is dismissed.
/// Observable, so a view that reads them is drawn again as they change.
@Observable
public final class LostMigraines: Sendable {
    /// What the record holds: the entries, in the order they were lost, and how many changes were made.
    fileprivate struct Contents {
        var entries: [LostMigraine] = []
        var changeCount = 0
    }

    @ObservationIgnored private let contents = Mutex(Contents())

    /// An empty record.
    public init() {}

    /// The entries lost, in the order they were, those done since included until they are put away.
    public var entries: [LostMigraine] {
        access(keyPath: \.entries)
        return contents.withLock { $0.entries }
    }

    /// How many entries were saved or removed from here since the app started, so a screen that shows
    /// the log can read it again when it changes.
    public var changeCount: Int {
        access(keyPath: \.changeCount)
        return contents.withLock { $0.changeCount }
    }

    // Failed again only when the try was made from here. An entry saved from here, then not removed on a
    // screen the person left, is lost anew, as its removal.
    /// Records that `change` to `entry` failed: a new entry last; one here already in its place, as
    /// failed again when it was being tried again.
    func insert(_ entry: MigraineEntry, change failed: LostMigraine.Change) {
        change { contents in
            guard let held = contents.entries.first(where: { $0.id == entry.id }) else {
                contents.entries.append(LostMigraine(entry: entry, change: failed, standing: .failed))
                return
            }
            contents.replace(with: LostMigraine(entry: entry, change: failed, standing: held.standing == .tryingAgain ? .failedAgain : .failed))
        }
    }

    // The log looks for an entry to remove by the hour it started in, so trying again with the start it
    // had before would find nothing and say it was removed; Health's copy goes by its kind too.
    /// Holds `entry`, whose start or kind the person changed, in place of the one with its identifier.
    /// Does nothing when that isn't here.
    public func update(_ entry: MigraineEntry) {
        guard let held = contents.withLock({ $0.entries.first { $0.id == entry.id } }) else { return }
        change { $0.replace(with: LostMigraine(entry: entry, change: held.change, standing: held.standing)) }
    }

    // The work runs in a task of its own, as a screen's does, so going to another screen doesn't
    // cancel it, and is the very work a screen starts: a removal takes Health's copy too, as Undo and a
    // deletion in the log do. What it ends in is what a screen that went away hands over: a saved entry
    // is kept and copied to Health at once, as nothing here offers Undo, and a change that failed comes
    // back here. The task is on the main actor for the changes it makes here (see the top of the type);
    // the log's own work isn't.
    /// Makes the change to the entry with `id` again, which runs to its end whatever becomes of the
    /// caller: saves the same entry, identifier and start included, and copies it to Health once it is
    /// in the log; or removes it from the log, and then from Health. An entry the log no longer holds
    /// counts as removed.
    ///
    /// The entries done earlier are put away, so the record says one thing at a time.
    ///
    /// - Parameters:
    ///   - id: The entry's identifier.
    ///   - log: The migraine log it is saved to or removed from.
    ///   - health: Apple Health, whose copy follows the log.
    ///   - records: The migraines not kept yet, and those whose copy in Health still has to be removed.
    ///   - queue: The shared queue every write to Health runs on, in order.
    /// - Returns: The work, which ends in the entry as it then stands, ``LostMigraine/Standing/done``
    ///   or ``LostMigraine/Standing/failedAgain``; nil when the entry isn't here, is done or is being
    ///   tried again already.
    @discardableResult
    public func retry(
        _ id: MigraineEntry.ID,
        log: MigraineLogStore,
        health: HealthService,
        records: HealthSyncRecords,
        queue: SerialTaskQueue
    ) -> Task<LostMigraine, Never>? {
        guard let lost = startTryingAgain(id) else { return nil }
        return Task { @MainActor in
            let work = switch lost.change {
            case .save: MigraineLogState.append(lost.entry, to: log, unkept: records.unkept)
            case .removal: MigraineLogState.remove(lost.entry, from: log, health: health, records: records, queue: queue)
            }
            let result = await work.value
            result.abandon(health: health, records: records, lost: self, queue: queue)
            guard result.changesTheLog else { return lost.standing(.failedAgain) }
            let done = lost.standing(.done)
            change { contents in
                contents.replace(with: done)
                contents.changeCount += 1
            }
            return done
        }
    }

    /// Drops the entry with `id`, unless it is being tried again. One not removed stays in the log.
    public func dismiss(_ id: MigraineEntry.ID) {
        change { contents in
            contents.entries.removeAll { $0.id == id && $0.standing != .tryingAgain }
        }
    }

    /// Puts away the entries done, which the person has been told of; the others stay.
    public func putAwayDone() {
        guard contents.withLock({ $0.entries.contains { $0.standing == .done } }) else { return }
        change { $0.entries.removeAll { $0.standing == .done } }
    }

    /// Marks the entry with `id` as being tried again and gives it, or nil when no try can start.
    private func startTryingAgain(_ id: MigraineEntry.ID) -> LostMigraine? {
        change { contents in
            guard let lost = contents.entries.first(where: { $0.id == id }), lost.standing.canTryAgain else { return nil }
            contents.entries.removeAll { $0.standing == .done }
            contents.replace(with: lost.standing(.tryingAgain))
            return lost
        }
    }

    /// Changes what the record holds, telling the views that read it.
    private func change<Value: Sendable>(_ body: (inout sending Contents) -> sending Value) -> Value {
        withMutation(keyPath: \.entries) {
            withMutation(keyPath: \.changeCount) {
                contents.withLock(body)
            }
        }
    }
}

extension LostMigraine.Standing {
    /// Whether another try can start: the change isn't made, and isn't being tried again.
    public var canTryAgain: Bool {
        switch self {
        case .failed, .failedAgain: true
        case .tryingAgain, .done: false
        }
    }
}

extension LostMigraine {
    /// The same entry and change with another standing.
    fileprivate func standing(_ standing: Standing) -> LostMigraine {
        LostMigraine(entry: entry, change: change, standing: standing)
    }
}

extension LostMigraines.Contents {
    /// Puts `lost` in the place of the one with its identifier.
    fileprivate mutating func replace(with lost: LostMigraine) {
        entries = entries.map { $0.id == lost.id ? lost : $0 }
    }
}

extension Container {
    // Cached: one record for as long as the app runs, shared by every screen that logs an entry and
    // the view that shows what was lost.
    /// The entries whose save or removal failed with no screen showing it.
    public static let lostMigraines = Factory(scope: .cached) { LostMigraines() }
}
