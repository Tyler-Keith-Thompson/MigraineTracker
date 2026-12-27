import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Synchronization

// Behind a seam, unlike the record of migraines not kept: it must outlive the app, as one that ended
// before the next catch-up would leave Health a migraine the person deleted. Identifiers alone: a
// removal finds the headache by its identifier, so nothing about the migraine is kept outside the
// sealed log. The caller that asks for a removal puts it in, on whatever thread it is on and while a job
// on the Health queue may be running, so each call is safe from any thread; only those jobs, one at a
// time, read it and take one out.
/// The migraines whose copy in Apple Health still has to be removed: the removal waits for its turn,
/// failed, or was cut short by the app's end. ``HealthSync`` puts one in as its removal is asked for,
/// tries it again at each catch-up, writes none of them back meanwhile, and takes one out once it is
/// removed, or once Health turns out never to have held it.
@Mockable
public protocol PendingHealthRemovals: Sendable {
    /// The identifiers of the migraines waiting, in no order.
    var identifiers: Set<MigraineEntry.ID> { get }

    /// Records that the copy of the migraine with `identifier` still has to be removed. Recording one
    /// again changes nothing.
    func insert(_ identifier: MigraineEntry.ID)

    /// Forgets the migraine with `identifier`. Does nothing when it wasn't waiting.
    func remove(_ identifier: MigraineEntry.ID)
}

// Behind a Mutex rather than in an actor: each call is a few instructions, and the protocol's calls
// are synchronous. Switch to an actor if a write ever has to await.
/// The record in memory alone, gone when the app ends: the module's default, which tests and
/// previews use.
final class _PendingHealthRemovals: PendingHealthRemovals {
    private let waiting = Mutex<Set<MigraineEntry.ID>>([])

    var identifiers: Set<MigraineEntry.ID> {
        waiting.withLock { $0 }
    }

    func insert(_ identifier: MigraineEntry.ID) {
        waiting.withLock { _ = $0.insert(identifier) }
    }

    func remove(_ identifier: MigraineEntry.ID) {
        waiting.withLock { _ = $0.remove(identifier) }
    }
}

// In UserDefaults, as the app's other small records are: random identifiers that say nothing of the
// person's health once their entries are gone. Rejected: a sealed file beside the log, more than a
// short list that is nearly always empty calls for. The Mutex makes each change one read and write.
/// The record kept between launches, as a list of identifiers in the app's defaults. One that isn't an
/// identifier is passed over.
final class PendingHealthRemovalsInDefaults: PendingHealthRemovals {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.pendingHealthRemovalsDefaults) private var defaults: UserDefaults
    private let changing = Mutex<Void>(())

    var identifiers: Set<MigraineEntry.ID> {
        Set((defaults.stringArray(forKey: Self.key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    func insert(_ identifier: MigraineEntry.ID) {
        change { $0.insert(identifier) }
    }

    func remove(_ identifier: MigraineEntry.ID) {
        change { $0.remove(identifier) }
    }

    /// Keeps the identifiers as `body` leaves them, unless it changes nothing.
    private func change(_ body: (inout Set<MigraineEntry.ID>) -> Void) {
        changing.withLock { _ in
            let current = identifiers
            var changed = current
            body(&changed)
            guard changed != current else { return }
            defaults.set(changed.map(\.uuidString).sorted(), forKey: Self.key)
        }
    }

    /// The defaults key the identifiers are kept under.
    static let key = "pendingHealthRemovals"
}

extension Container {
    // Cached: one record for as long as the app runs, as the Health queue that uses it is.
    /// The migraines whose copy in Apple Health still has to be removed, in memory by default; the app
    /// registers ``pendingHealthRemovalsInDefaults``.
    ///
    /// A job on the Health queue runs in the queue's own task, so it takes the record as a value
    /// rather than resolving it.
    public static let pendingHealthRemovals = Factory(scope: .cached) { _PendingHealthRemovals() as PendingHealthRemovals }

    /// The migraines whose copy in Apple Health still has to be removed, kept between launches in
    /// `pendingHealthRemovalsDefaults`.
    public static let pendingHealthRemovalsInDefaults = Factory(scope: .cached) { PendingHealthRemovalsInDefaults() as PendingHealthRemovals }

    /// The defaults the identifiers are kept in.
    package static let pendingHealthRemovalsDefaults = Factory { UserDefaults.standard }
}
