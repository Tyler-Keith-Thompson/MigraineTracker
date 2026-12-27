import Foundation
import MigraineLog
import WatchTransfer

// Every entry rather than the last one alone: a migraine, a headache and a migraine again within two
// hours is a probable repeat too. Kept in memory rather than read from the watch's log, which drops an
// entry once the iPhone has it.
/// The entries this screen logged lately that weren't taken back, which another tap may repeat.
struct RecentEntries: Hashable, Sendable {
    /// The entries, in the order they were logged.
    private(set) var entries: [MigraineEntry] = []

    /// Takes in what a save or a removal ended in: an entry logged is added, one removed is forgotten,
    /// and one whose removal failed stays. Entries `now` is more than two hours from are dropped.
    ///
    /// - Parameters:
    ///   - state: The state the save or the removal ended in.
    ///   - now: When it ended.
    mutating func update(with state: WatchLogState, at now: Date) {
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

    /// The entry with the latest start that a tap for `kind` at `now` probably repeats, or `nil`.
    ///
    /// - Parameters:
    ///   - kind: The kind of pain the tap logs.
    ///   - now: When the person tapped.
    func newestRepeat(of kind: PainKind, at now: Date) -> MigraineEntry? {
        entries
            .filter { $0.isProbablyRepeated(by: kind, at: now) }
            .max { $0.start < $1.start }
    }
}
