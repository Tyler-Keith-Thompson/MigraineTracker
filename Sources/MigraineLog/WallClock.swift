import DependencyInjection
import Foundation
import Mockable

// A seam because the tests must pin the time a migraine is logged at ("Migraine logged at 3:42 PM"),
// and a tap carries no input the time could be passed in with. AGENTS.md's "time is a dependency"
// covers code that waits; this covers reading the time of day.
//
// A seam of its own rather than an `AnyClock<Duration>`: the clocks swift-clocks and the standard
// library give count durations from an instant of their own and can't say what time of day it is,
// and an entry's start is a date. Rejected: a date worked out from a continuous clock and the date
// it was made at, which drifts from the phone's time whenever the system sets its clock; and
// conforming `Date` to `InstantProtocol` for a clock of dates, a conformance Foundation's own
// `UTCClock` will declare, which would then clash. When the SDK has `UTCClock`, it is the clock to
// take.
/// The time of day, as the phone's clock gives it.
@Mockable
public protocol WallClock: Sendable {
    /// The time now.
    var now: Date { get }
}

struct _WallClock: WallClock {
    var now: Date {
        Date()
    }
}

extension Container {
    // Unique: the clock holds nothing, so each resolution may as well make its own.
    /// The clock a migraine's start is read from when the person logs one: the phone's.
    public static let migraineLogClock = Factory { _WallClock() as WallClock }
}
