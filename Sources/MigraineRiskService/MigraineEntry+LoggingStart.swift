import Foundation
import MigraineLog

// Of any kind rather than of each: a person who logs headaches is logging, and a day without a
// migraine logged since then is a day without one. Rejected: each kind's own first entry, which
// would leave a kind logged late with no ordinary hours before its first entry though the person
// was logging every day.
extension Collection<MigraineEntry> {
    /// When the person began logging: the start of the earliest entry of any kind, or `nil` with
    /// none.
    ///
    /// - Complexity: O(*n*) for *n* entries.
    var loggingStart: Date? {
        map(\.start).min()
    }
}
