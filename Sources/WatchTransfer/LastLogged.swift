import Clocks
import Foundation
import MigraineLog
import Synchronization

// Kept by the sender rather than in WatchLogState: Siri's log intent makes a logged state too, for the
// record of recent entries, and has no Undo to count. One entry alone, as the screen offers Undo for one
// at a time, and its next tap sends the one before it.
// Behind a Mutex rather than in an actor: a tap takes the next state from the sender synchronously, and
// nothing here awaits. Switch to an actor if a write ever has to.
/// What the sender remembers of the entry the screen logged last, so work the screen starts again for the
/// same state goes on from where it was: when Undo's time runs out, and whether the entry was sent.
final class LastLogged: Sendable {
    private struct Held {
        var undo: (id: UUID, deadline: AnyClock<Duration>.Instant)?
        var sent: UUID?
    }

    private let held = Mutex(Held())

    /// When Undo's time for `entry` runs out: `deadline` the first time it is asked for, and that same
    /// moment each time after.
    ///
    /// - Parameters:
    ///   - entry: The entry logged.
    ///   - deadline: When it runs out if this is the first the record hears of `entry`.
    @discardableResult
    func undoDeadline(for entry: MigraineEntry, startingWith deadline: AnyClock<Duration>.Instant) -> AnyClock<Duration>.Instant {
        held.withLock { held in
            if let undo = held.undo, undo.id == entry.id { return undo.deadline }
            held.undo = (entry.id, deadline)
            return deadline
        }
    }

    /// Whether the caller is the one to send `entry`: `true` the first time, and `false` after that,
    /// until ``sendFailed(_:)``.
    func claimSend(of entry: MigraineEntry) -> Bool {
        held.withLock { held in
            guard held.sent != entry.id else { return false }
            held.sent = entry.id
            return true
        }
    }

    /// Lets `entry` be sent again, as sending it failed.
    func sendFailed(_ entry: MigraineEntry) {
        held.withLock { held in
            if held.sent == entry.id { held.sent = nil }
        }
    }
}
