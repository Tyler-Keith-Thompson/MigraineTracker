import Afluent
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Observation
import Synchronization

/// An entry the log didn't save, with no screen left showing that, and where saving it again stands.
public struct LostMigraine: Identifiable, Hashable, Sendable {
    /// Where saving the entry again stands.
    public enum Standing: Hashable, Sendable {
        /// It wasn't saved, and hasn't been tried again.
        case notSaved
        /// It is being saved again.
        case saving
        /// It was tried again and still wasn't saved.
        case stillNotSaved
        /// It was tried again and saved.
        case saved
    }

    /// The entry, as the person logged it.
    public let entry: MigraineEntry
    /// Where saving it again stands.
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
// hand in `entries` and `savedCount`, as the macro makes only stored variables observable, which a
// Sendable class can't have.
/// The entries whose save failed once no screen showed it: ``MigraineLogState/abandon(health:records:lost:queue:)``
/// puts each one in, and the app's first view shows them until each is saved or dismissed. Observable, so
/// a view that reads them is drawn again as they change.
@Observable
public final class LostMigraines: Sendable {
    /// What the record holds: the entries, in the order they were lost, and how many were saved.
    fileprivate struct Contents {
        var entries: [LostMigraine] = []
        var savedCount = 0
    }

    @ObservationIgnored private let contents = Mutex(Contents())

    /// An empty record.
    public init() {}

    /// The entries lost, in the order they were, those saved since included until they are put away.
    public var entries: [LostMigraine] {
        access(keyPath: \.entries)
        return contents.withLock { $0.entries }
    }

    /// How many entries were saved from here since the app started, so a screen that shows the log
    /// can read it again when it changes.
    public var savedCount: Int {
        access(keyPath: \.savedCount)
        return contents.withLock { $0.savedCount }
    }

    /// Records that `entry` wasn't saved: a new one last, or, when it is here already, as still not
    /// saved, in its place.
    func insert(_ entry: MigraineEntry) {
        change { contents in
            if contents.entries.contains(where: { $0.id == entry.id }) {
                contents.replace(entry, with: .stillNotSaved)
            } else {
                contents.entries.append(LostMigraine(entry: entry, standing: .notSaved))
            }
        }
    }

    // The save runs in a task of its own, as a screen's does, so going to another screen doesn't
    // cancel it. What it ends in is what a screen that went away hands over: a saved entry is kept and
    // copied to Health at once, as nothing here offers Undo, and one not saved comes back here. The task
    // is on the main actor for the changes it makes here (see the top of the type); the log's own work
    // isn't.
    /// Saves the entry with `id` again, the same entry, identifier and start included, and copies it
    /// to Health once it is in the log. It runs to its end whatever becomes of the caller.
    ///
    /// The entries saved earlier are put away, so the record says one thing at a time.
    ///
    /// - Parameters:
    ///   - id: The entry's identifier.
    ///   - log: The migraine log it is saved to.
    ///   - health: Apple Health, which it is copied to.
    ///   - records: The migraines not kept yet, and those whose copy in Health still has to be removed.
    ///   - queue: The shared queue every write to Health runs on, in order.
    /// - Returns: The work, which ends in the entry as it then stands, ``LostMigraine/Standing/saved``
    ///   or ``LostMigraine/Standing/stillNotSaved``; nil when the entry isn't here, is saved or is being
    ///   saved already.
    @discardableResult
    public func retry(
        _ id: MigraineEntry.ID,
        log: MigraineLogStore,
        health: HealthService,
        records: HealthSyncRecords,
        queue: SerialTaskQueue
    ) -> Task<LostMigraine, Never>? {
        guard let entry = startSaving(id) else { return nil }
        return Task { @MainActor in
            let result = await MigraineLogState.append(entry, to: log, unkept: records.unkept).value
            result.abandon(health: health, records: records, lost: self, queue: queue)
            guard case .logged = result else { return LostMigraine(entry: entry, standing: .stillNotSaved) }
            change { contents in
                contents.replace(entry, with: .saved)
                contents.savedCount += 1
            }
            return LostMigraine(entry: entry, standing: .saved)
        }
    }

    /// Drops the entry with `id`, unless it is being saved.
    public func dismiss(_ id: MigraineEntry.ID) {
        change { contents in
            contents.entries.removeAll { $0.id == id && $0.standing != .saving }
        }
    }

    /// Puts away the entries saved, which the person has been told of; those not saved stay.
    public func putAwaySaved() {
        guard contents.withLock({ $0.entries.contains { $0.standing == .saved } }) else { return }
        change { $0.entries.removeAll { $0.standing == .saved } }
    }

    /// Marks the entry with `id` as being saved and gives it, or nil when no save of it can start.
    private func startSaving(_ id: MigraineEntry.ID) -> MigraineEntry? {
        change { contents in
            guard let lost = contents.entries.first(where: { $0.id == id }), lost.standing.canBeSaved else { return nil }
            contents.entries.removeAll { $0.standing == .saved }
            contents.replace(lost.entry, with: .saving)
            return lost.entry
        }
    }

    /// Changes what the record holds, telling the views that read it.
    private func change<Value: Sendable>(_ body: (inout sending Contents) -> sending Value) -> Value {
        withMutation(keyPath: \.entries) {
            withMutation(keyPath: \.savedCount) {
                contents.withLock(body)
            }
        }
    }
}

extension LostMigraine.Standing {
    /// Whether a save can start: the entry isn't saved, and isn't being saved.
    public var canBeSaved: Bool {
        switch self {
        case .notSaved, .stillNotSaved: true
        case .saving, .saved: false
        }
    }
}

extension LostMigraines.Contents {
    /// Gives the entry with `entry`'s identifier another standing, in its place.
    fileprivate mutating func replace(_ entry: MigraineEntry, with standing: LostMigraine.Standing) {
        entries = entries.map { $0.id == entry.id ? LostMigraine(entry: entry, standing: standing) : $0 }
    }
}

extension Container {
    // Cached: one record for as long as the app runs, shared by every screen that logs an entry and
    // the view that shows what was lost.
    /// The entries whose save failed with no screen showing it.
    public static let lostMigraines = Factory(scope: .cached) { LostMigraines() }
}
