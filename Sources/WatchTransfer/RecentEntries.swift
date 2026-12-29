import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Synchronization

// Every entry rather than the last one alone: a migraine, a headache and a migraine again within two
// hours is a probable repeat too. Kept in memory rather than read from the watch's log, which drops an
// entry once the iPhone has it. The RecentLogKeeper keeps a copy for the Smart Stack's button and the next
// launch.
// Behind a Mutex rather than in an actor: the screen asks it synchronously on the main actor, as the
// person taps, while Siri's log intent reads and writes it from a queue of its own, and a tap that
// awaited an answer could log before it had one. Switch to an actor if a write ever has to await.
/// The entries logged on this watch lately that weren't taken back, from the screen, the Smart Stack or by
/// Siri, which another request may repeat, and the last one that couldn't be saved.
public final class RecentEntries: Sendable {
    private let held = Mutex(RecentLog())
    /// The record, then each change to it.
    private let logs = CurrentValueSubject(RecentLog())

    /// An empty record.
    public init() {}

    /// The record as it stands: the entries, and the last one that couldn't be saved.
    package var log: RecentLog {
        held.withLock { $0 }
    }

    /// The entries, in the order they were logged.
    package var entries: [MigraineEntry] { log.entries }

    /// The record as it stands, then as it is after each change, until the task reading it is cancelled.
    package func changes() -> CurrentValueSubject<RecentLog> { logs }

    /// Takes in what a save or a removal ended in: an entry logged is added, one removed is forgotten,
    /// one whose removal failed stays, and one that couldn't be saved is remembered until one of its kind
    /// is. Those `now` is more than two hours from are dropped.
    ///
    /// - Parameters:
    ///   - state: The state the save or the removal ended in.
    ///   - now: When it ended.
    public func update(with state: WatchLogState, at now: Date) {
        change { log in
            log.dropOld(at: now)
            switch state {
            case .logged(let entry):
                if log.unsaved?.kind == entry.kind { log.unsaved = nil }
                // The Smart Stack's button takes in the entry it would have repeated, which may be here.
                guard !log.holds(entry) else { return }
                log.entries.append(entry)
            case .removed(let entry):
                log.entries.removeAll { $0.id == entry.id }
            case .failed(let entry):
                log.unsaved = entry
            case .ready, .saving, .kept, .removing, .notRemoved:
                break
            }
        }
    }

    /// Takes in the record an earlier launch kept, under what this one logged already. What `now` is more
    /// than two hours from is left out.
    ///
    /// - Parameters:
    ///   - kept: The record as the earlier launch left it.
    ///   - now: When it is taken in.
    package func restore(_ kept: RecentLog, at now: Date) {
        change { log in
            log.entries = kept.entries.filter { !log.holds($0) } + log.entries
            log.unsaved = log.unsaved ?? kept.unsaved
            log.dropOld(at: now)
        }
    }

    /// The entry with the latest start that a request for `kind` at `now` probably repeats, or `nil`.
    ///
    /// - Parameters:
    ///   - kind: The kind of pain asked to be logged.
    ///   - now: When the person asked.
    public func newestRepeat(of kind: PainKind, at now: Date) -> MigraineEntry? {
        log.newestRepeat(of: kind, at: now)
    }

    // Sent under the lock, so the changes are read in the order they were made. Nothing the subject does
    // calls back in here.
    /// Changes the record and tells its readers.
    private func change(_ body: (inout RecentLog) -> Void) {
        held.withLock { log in
            body(&log)
            logs.send(log)
        }
    }
}

extension RecentLog {
    /// Whether the record holds `entry`.
    fileprivate func holds(_ entry: MigraineEntry) -> Bool {
        entries.contains { $0.id == entry.id }
    }

    /// Drops what `now` is more than two hours from.
    fileprivate mutating func dropOld(at now: Date) {
        entries.removeAll { $0.isOld(at: now) }
        if unsaved?.isOld(at: now) == true { unsaved = nil }
    }
}

extension MigraineEntry {
    /// Whether `now` is more than two hours from the entry's start, either side.
    fileprivate func isOld(at now: Date) -> Bool {
        abs(now.timeIntervalSince(start)) > Self.repeatWindow
    }
}

extension Container {
    // Cached: one record for as long as the app runs, shared by the screen and Siri, so each asks about
    // what the other logged.
    /// The record of the entries logged on this watch lately.
    public static let recentEntries = Factory(scope: .cached) { RecentEntries() }
}
