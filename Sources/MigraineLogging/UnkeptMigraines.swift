import DependencyInjection
import MigraineLog
import Synchronization

// One record for the whole app rather than one per screen: a catch-up queued by one screen can run
// while another screen offers Undo, and that screen's own state is out of the first one's reach.
// Behind a Mutex rather than in an actor: the screens write it synchronously on the main actor, as
// the state that offers Undo changes, and a job on the Health queue reads it, so an actor's hop would
// let a catch-up read it between a tap and its write. Switch to an actor if a write ever has to await.
/// The migraines that aren't kept yet, on every screen: being saved, or offered for Undo, which can
/// still take them back, and those kept whose write to Health hasn't run yet. ``HealthSync``'s
/// catch-ups write none of them; the job that takes a kept one out writes it.
public final class UnkeptMigraines: Sendable {
    private let identifiers = Mutex<Set<MigraineEntry.ID>>([])

    /// An empty record.
    public init() {}

    /// Records `entry` as not kept.
    ///
    /// - Returns: Whether `entry` wasn't recorded already, so of several callers logging one entry
    ///   only one goes on.
    @discardableResult
    public func insert(_ entry: MigraineEntry) -> Bool {
        identifiers.withLock { $0.insert(entry.id).inserted }
    }

    /// Records `entry` as kept, or as gone from the log. Does nothing when it wasn't recorded.
    ///
    /// - Returns: Whether `entry` was recorded, so of several callers only one takes it out.
    @discardableResult
    public func remove(_ entry: MigraineEntry) -> Bool {
        identifiers.withLock { $0.remove(entry.id) != nil }
    }

    /// Whether the migraine with identifier `id` isn't kept yet.
    public func contains(_ id: MigraineEntry.ID) -> Bool {
        identifiers.withLock { $0.contains(id) }
    }
}

extension Container {
    // Cached: one record for as long as the app runs, shared by every screen, as the Health queue is.
    /// The record of the migraines not kept yet, which every screen that logs one writes to and every
    /// catch-up to Health reads.
    ///
    /// A job on the Health queue runs in the queue's own task, so it takes the record as a value
    /// rather than resolving it.
    public static let unkeptMigraines = Factory(scope: .cached) { UnkeptMigraines() }
}
