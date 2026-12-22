import Synchronization

// An atomic counter rather than a Mutex or an actor: one integer, read on every screen appearance
// and advanced after every write, needs neither a lock held across work nor a hop. A class, as each
// copy of the store struct must advance and read the same count.
// The same few lines are in the other store's module: a module of their own would couple the
// pressure history and the migraine log, which know nothing of each other.
/// How many calls that can change what a read returns the store has finished since it was made.
final class StoreRevision: Sendable {
    private let count = Atomic<Int>(0)

    /// The number of changing calls finished so far.
    var current: Int {
        count.load(ordering: .acquiring)
    }

    /// Counts one more changing call, once it has finished.
    func advance() {
        count.wrappingAdd(1, ordering: .releasing)
    }
}
