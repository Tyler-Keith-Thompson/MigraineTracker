import Foundation
import Synchronization

// The tracker stamps each event with this, and the client each new anonymous identifier's start, so
// both read one clock that never goes back: an event tracked before the person opted out or asked
// for a new identifier is stamped earlier than the change, and one tracked after, later, even when
// the device's clock is set back between them. It starts no earlier than the latest change kept, so
// a clock set back across a relaunch can't stamp a new event into an identifier already given up.
// A Mutex rather than an actor: the tracker reads it synchronously, on the thread that tracks.
/// The wall clock's time, each reading later than the one before.
final class MonotonicTimestamps: Sendable {
    private let last: Mutex<Date>

    /// Timestamps from now on, none earlier than `floor` or the same as it.
    ///
    /// - Parameter floor: A time every timestamp comes after; none by default.
    init(after floor: Date = .distantPast) {
        last = Mutex(floor)
    }

    /// The time now, or just after the last timestamp when the clock reads that or earlier.
    func next() -> Date {
        last.withLock { last in
            let now = Date.now
            last = now > last ? now : Date(timeIntervalSinceReferenceDate: last.timeIntervalSinceReferenceDate.nextUp)
            return last
        }
    }
}
