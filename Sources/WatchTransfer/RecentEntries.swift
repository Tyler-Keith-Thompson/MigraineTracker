import DependencyInjection
import Foundation
import MigraineLog
import Synchronization

// Every entry rather than the last one alone: a migraine, a headache and a migraine again within two
// hours is a probable repeat too. Kept in memory rather than read from the watch's log, which drops an
// entry once the iPhone has it.
// Behind a Mutex rather than in an actor: the screen asks it synchronously on the main actor, as the
// person taps, while Siri's log intent reads and writes it from a queue of its own, and a tap that
// awaited an answer could log before it had one. Switch to an actor if a write ever has to await.
/// The entries logged on this watch lately that weren't taken back, from the screen or by Siri, which
/// another request may repeat.
public final class RecentEntries: Sendable {
    private let held = Mutex<[MigraineEntry]>([])

    /// An empty record.
    public init() {}

    /// The entries, in the order they were logged.
    package var entries: [MigraineEntry] {
        held.withLock { $0 }
    }

    /// Takes in what a save or a removal ended in: an entry logged is added, one removed is forgotten,
    /// and one whose removal failed stays. Entries `now` is more than two hours from are dropped.
    ///
    /// - Parameters:
    ///   - state: The state the save or the removal ended in.
    ///   - now: When it ended.
    public func update(with state: WatchLogState, at now: Date) {
        held.withLock { entries in
            entries.removeAll { abs(now.timeIntervalSince($0.start)) > MigraineEntry.repeatWindow }
            switch state {
            case .logged(let entry):
                entries.append(entry)
            case .removed(let entry):
                entries.removeAll { $0.id == entry.id }
            case .ready, .saving, .kept, .removing, .notRemoved, .failed:
                break
            }
        }
    }

    /// The entry with the latest start that a request for `kind` at `now` probably repeats, or `nil`.
    ///
    /// - Parameters:
    ///   - kind: The kind of pain asked to be logged.
    ///   - now: When the person asked.
    public func newestRepeat(of kind: PainKind, at now: Date) -> MigraineEntry? {
        entries
            .filter { $0.isProbablyRepeated(by: kind, at: now) }
            .max { $0.start < $1.start }
    }
}

extension Container {
    // Cached: one record for as long as the app runs, shared by the screen and Siri, so each asks about
    // what the other logged.
    /// The record of the entries logged on this watch lately.
    public static let recentEntries = Factory(scope: .cached) { RecentEntries() }
}
