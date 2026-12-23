import Synchronization

// The sync engine hands back what it fetched once, clearing it as it does (SyncEngineEvents), and
// the engine lives on across the passes of a launch, so what a pass took and failed to take in (a
// store that can't mark its records unsynced or keep them, or a state that can't be written) would
// otherwise be gone for the launch: a deleted zone would never have the records marked unsynced, and
// what was fetched would never reach the inbox. So it waits here, in the order it was taken, and the
// next pass takes it in first, which keeps what came before a deletion ahead of the marking. Nothing
// is kept across launches: a relaunch makes the engine again from the state written last, which
// predates whatever was lost, so it is fetched again.
// Rejected: a flag in SyncState for a deletion still to mark, which covers neither a state that
// failed to be written nor the records fetched; and starting the engine again from the state
// written last, which fetches everything again and mixes the new engine's events with the old one's
// still under way.
// A class, as every copy of the sync shares it, with the list behind a Mutex: the passes run one at
// a time (SyncPasses), so nothing contends, and each call stays synchronous rather than hopping to
// an actor. An actor would be the pick once a call has to await while it holds the list.
/// What the passes of this launch took from the sync engine and didn't take in, in the order taken.
final class UnkeptArrivals: Sendable {
    private let arrivals = Mutex<[Arrival]>([])

    /// The one taken earliest, or nil when every one was taken in.
    var first: Arrival? {
        arrivals.withLock { $0.first }
    }

    /// Keeps `arrival`, after every one taken before it.
    func append(_ arrival: Arrival) {
        arrivals.withLock { $0.append(arrival) }
    }

    /// Forgets the one taken earliest, once it was taken in; nothing when there is none.
    func removeFirst() {
        arrivals.withLock { arrivals in
            guard !arrivals.isEmpty else { return }
            arrivals.removeFirst()
        }
    }

    /// Forgets every one, as when they came from another account's zone.
    func removeAll() {
        arrivals.withLock { $0.removeAll() }
    }
}
