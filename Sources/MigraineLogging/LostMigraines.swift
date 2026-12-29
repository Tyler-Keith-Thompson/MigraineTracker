import Afluent
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Observation
import Synchronization

// What failed apart from where trying it again stands, as each change goes through every standing, so
// no pair of the two is one that can't be.
/// An entry whose save, removal or edit failed with no screen left showing that, and where trying it
/// again stands.
public struct LostMigraine: Identifiable, Hashable, Sendable {
    /// What the person asked of the log, which it didn't do.
    public enum Change: Hashable, Sendable {
        /// Saving the entry: the log doesn't hold it.
        case save
        /// Removing the entry, by Undo or in the log: the log still holds it.
        case removal
        /// Changing the entry's start, its kind or what came before it: the log still holds it as it was.
        case edit(EntryEdit)
    }

    /// What a change is of.
    fileprivate enum Subject: Hashable {
        /// Whether the log holds the entry: a save or a removal.
        case presence
        case start
        case kind
        case triggers
    }

    // By what the change is of, so edits of two things about one entry are both told, and a later one of
    // the same thing takes the first one's place, whose value the person no longer wants.
    /// What tells one lost change from another: its entry, and what it changes, whatever the value asked for.
    public struct Identifier: Hashable, Sendable {
        /// The entry's identifier.
        fileprivate let entry: MigraineEntry.ID
        fileprivate let subject: Subject

        /// The identifier of `change` to `entry`.
        public init(of change: Change, to entry: MigraineEntry) {
            self.entry = entry.id
            subject = switch change {
            case .save, .removal: .presence
            case .edit(.start): .start
            case .edit(.kind): .kind
            case .edit(.triggers): .triggers
            }
        }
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

    /// The entry: as the person logged it, for a save, or else as the log holds it.
    public let entry: MigraineEntry
    /// What failed.
    public let change: Change
    /// Where trying it again stands.
    public let standing: Standing

    /// The entry and what the change is of.
    public var id: Identifier { Identifier(of: change, to: entry) }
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
/// The entries whose save, removal or edit failed once no screen showed it:
/// ``MigraineLogState/abandon(health:records:lost:queue:)`` and ``abandon(_:to:isMade:)`` put each one
/// in, and the app's first view shows them until the change is made or each is dismissed.
/// Observable, so a view that reads them is drawn again as they change.
@Observable
public final class LostMigraines: Sendable {
    /// What the record holds: the entries, in the order they were lost, and how often the log changed.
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

    /// How many times the log changed since the app started with no screen showing that end: an entry
    /// saved, removed or edited from here, or on a screen the person had left. A screen that shows the log,
    /// which may have read it before the change ended, reads it again when this changes.
    public var changeCount: Int {
        access(keyPath: \.changeCount)
        return contents.withLock { $0.changeCount }
    }

    // Failed again only when the try was made from here. An entry saved from here, then not removed on a
    // screen the person left, is lost anew, as its removal.
    /// Records that `change` to `entry` failed: a new one last; one here already, whatever value it
    /// asked for, in its place, as failed again when it was being tried again.
    func insert(_ entry: MigraineEntry, change failed: LostMigraine.Change) {
        change { contents in
            guard let held = contents.entries.first(where: { $0.id == LostMigraine.Identifier(of: failed, to: entry) }) else {
                contents.entries.append(LostMigraine(entry: entry, change: failed, standing: .failed))
                return
            }
            contents.replace(with: LostMigraine(entry: entry, change: failed, standing: held.standing == .tryingAgain ? .failedAgain : .failed))
        }
    }

    /// Takes over how `edit` to `entry` ended when no screen shows this end: one that failed is held
    /// here, for the app to tell of; one that was made is counted, and nothing is said of it.
    ///
    /// - Parameters:
    ///   - edit: The change asked for.
    ///   - entry: The entry as it was before the change.
    ///   - isMade: Whether the log made the change.
    public func abandon(_ edit: EntryEdit, to entry: MigraineEntry, isMade: Bool) {
        if isMade {
            logChanged()
        } else {
            insert(entry, change: .edit(edit))
        }
    }

    /// Counts a change of the log whose end no screen showed, once the log has made it.
    func logChanged() {
        change { $0.changeCount += 1 }
    }

    // The log looks for an entry by the hour it started in, so trying again with the start it had before
    // would find nothing and say it was removed; Health's copy goes by its kind too. A failed edit of the
    // same thing goes, as trying it again would undo this one.
    /// Follows `edit`, which a screen made to the entry with `id`: every change held for that entry holds
    /// it as it is now, and an earlier edit of the same thing is dropped.
    public func made(_ edit: EntryEdit, to id: MigraineEntry.ID) {
        guard contents.withLock({ $0.entries.contains { $0.entry.id == id } }) else { return }
        change { contents in
            contents.follow(edit, to: id)
            contents.entries.removeAll { $0.entry.id == id && $0.id == LostMigraine.Identifier(of: .edit(edit), to: $0.entry) }
        }
    }

    // One being tried again ends as done, since the entry it looks for is gone.
    /// Drops what is held for `entry`, which is gone from the log: its edits, which nothing is left to
    /// make to, and its save or removal unless that is being tried again.
    public func removed(_ entry: MigraineEntry) {
        guard contents.withLock({ $0.entries.contains { $0.entry.id == entry.id } }) else { return }
        change { contents in
            contents.entries.removeAll { $0.entry.id == entry.id && !($0.id.subject == .presence && $0.standing == .tryingAgain) }
        }
    }

    // The work runs in a task of its own, as a screen's does, so going to another screen doesn't
    // cancel it, and is the very work a screen starts: a removal takes Health's copy too, as Undo and a
    // deletion in the log do, and an edit replaces it, as the screens' does. What it ends in is what a
    // screen that went away hands over: a saved entry is kept and copied to Health at once, as nothing
    // here offers Undo, and a change that failed comes back here. The task is on the main actor for the
    // changes it makes here (see the top of the type); the log's own work isn't.
    /// Makes the lost change with `id` again, which runs to its end whatever becomes of the caller:
    /// saves the same entry, identifier and start included, and copies it to Health once it is in the
    /// log; removes it from the log, and then from Health; or makes the same edit, and then replaces
    /// Health's copy when it holds what was changed. An entry the log no longer holds counts as removed.
    ///
    /// The changes made earlier are put away, so the record says one thing at a time.
    ///
    /// - Parameters:
    ///   - id: The lost change's identifier.
    ///   - log: The migraine log it is made to.
    ///   - health: Apple Health, whose copy follows the log.
    ///   - records: The migraines not kept yet, and those whose copy in Health still has to be removed.
    ///   - queue: The shared queue every write to Health runs on, in order.
    /// - Returns: The work, which ends in the change as it then stands, ``LostMigraine/Standing/done``
    ///   or ``LostMigraine/Standing/failedAgain``, or in nil when it was dropped meanwhile; nil when the
    ///   change isn't here, is made, or it or another to the same entry is being tried again already.
    @discardableResult
    public func retry(
        _ id: LostMigraine.Identifier,
        log: MigraineLogStore,
        health: HealthService,
        records: HealthSyncRecords,
        queue: SerialTaskQueue
    ) -> Task<LostMigraine?, Never>? {
        guard let lost = startTryingAgain(id) else { return nil }
        return Task { @MainActor in
            switch lost.change {
            case .save:
                let result = await MigraineLogState.append(lost.entry, to: log, unkept: records.unkept).value
                result.abandon(health: health, records: records, lost: self, queue: queue)
                return end(id, isMade: result.changesTheLog)
            case .removal:
                let result = await MigraineLogState.remove(lost.entry, from: log, health: health, records: records, queue: queue).value
                result.abandon(health: health, records: records, lost: self, queue: queue)
                return end(id, isMade: result.changesTheLog)
            case .edit(let edit):
                let isMade = await edit.make(to: lost.entry, in: log, health: health, records: records, queue: queue).value
                if isMade {
                    change { $0.follow(edit, to: lost.entry.id) }
                    logChanged()
                }
                return end(id, isMade: isMade)
            }
        }
    }

    /// Drops the lost change with `id`, unless it is being tried again. The log stays as it is.
    public func dismiss(_ id: LostMigraine.Identifier) {
        change { contents in
            contents.entries.removeAll { $0.id == id && $0.standing != .tryingAgain }
        }
    }

    /// Puts away the entries done, which the person has been told of; the others stay.
    public func putAwayDone() {
        guard contents.withLock({ $0.entries.contains { $0.standing == .done } }) else { return }
        change { $0.entries.removeAll { $0.standing == .done } }
    }

    /// Marks the lost change with `id` as being tried again and gives it, or nil when no try can start.
    private func startTryingAgain(_ id: LostMigraine.Identifier) -> LostMigraine? {
        change { contents in
            guard let lost = contents.entries.first(where: { $0.id == id }), contents.entries.canTryAgain(lost) else { return nil }
            contents.entries.removeAll { $0.standing == .done }
            contents.replace(with: lost.standing(.tryingAgain))
            return lost
        }
    }

    // As held now rather than as the try started, since the entry can have been edited meanwhile.
    /// Says how the try of the lost change with `id` ended and gives it, or nil when it was dropped meanwhile.
    private func end(_ id: LostMigraine.Identifier, isMade: Bool) -> LostMigraine? {
        change { contents in
            guard let held = contents.entries.first(where: { $0.id == id }) else { return nil }
            let ended = held.standing(isMade ? .done : .failedAgain)
            contents.replace(with: ended)
            return ended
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
    fileprivate var canTryAgain: Bool {
        switch self {
        case .failed, .failedAgain: true
        case .tryingAgain, .done: false
        }
    }
}

extension [LostMigraine] {
    // One at a time for an entry: the log finds an entry by its start, which another try may be moving.
    /// Whether another try of `lost`, which this holds, can start: its change isn't made, and no change to
    /// its entry is being tried again.
    public func canTryAgain(_ lost: LostMigraine) -> Bool {
        lost.standing.canTryAgain && !contains { $0.entry.id == lost.entry.id && $0.standing == .tryingAgain }
    }
}

extension LostMigraine {
    /// The same entry and change with another standing.
    fileprivate func standing(_ standing: Standing) -> LostMigraine {
        LostMigraine(entry: entry, change: change, standing: standing)
    }
}

extension LostMigraines.Contents {
    /// Makes `edit` to the entry with `id` in every change held for it.
    fileprivate mutating func follow(_ edit: EntryEdit, to id: MigraineEntry.ID) {
        entries = entries.map { lost in
            guard lost.entry.id == id else { return lost }
            return LostMigraine(entry: edit.applied(to: lost.entry), change: lost.change, standing: lost.standing)
        }
    }

    /// Puts `lost` in the place of the one with its identifier.
    fileprivate mutating func replace(with lost: LostMigraine) {
        entries = entries.map { $0.id == lost.id ? lost : $0 }
    }
}

extension Container {
    // Cached: one record for as long as the app runs, shared by every screen that logs an entry and
    // the view that shows what was lost.
    /// The entries whose save, removal or edit failed with no screen showing it.
    public static let lostMigraines = Factory(scope: .cached) { LostMigraines() }
}
