import HealthService
import Synchronization

/// What a read of the Health data left out because HealthKit couldn't read it: the kinds, and
/// whether the medication doses.
struct HealthReadGaps: Hashable {
    /// The kinds HealthKit couldn't read.
    let unreadKinds: Set<HealthDataType>
    /// Whether HealthKit couldn't read the medication doses.
    let medicationDosesUnread: Bool

    /// What `samples` left out, or `nil` when they left out nothing.
    init?(_ samples: HealthSamples) {
        guard !samples.unreadKinds.isEmpty || samples.medicationDosesUnread else { return nil }
        unreadKinds = samples.unreadKinds
        medicationDosesUnread = samples.medicationDosesUnread
    }
}

// A kind HealthKit can never read on this device (one its database never answers for) would
// otherwise leave every read partial, so no model would ever be kept and every risk would fit again
// and read a year of history. The same gaps twice in a row are taken as how Health stands rather
// than a failure for now: a persistent one costs a single fit again, a passing one is still tried
// again. A Mutex rather than an actor, as LastAssessment: only the queue's jobs read and write it,
// one at a time, so it needs no hops, only to be Sendable. A class so the service's copies share
// it. Rejected: never keeping a model fitted with a gap (a gap that never closes refits every
// time), keeping one whatever the gaps (a database locked for a background refresh would leave
// Health out of the model for the hour).
/// The gaps of the last read of the Health data that left something out, in this process, so a
/// read that leaves out the same again counts as complete.
final class LastHealthReadGaps: Sendable {
    private let last = Mutex<HealthReadGaps?>(nil)

    /// Whether `gaps` are those the last read that left something out left out; remembers them as
    /// the last either way.
    func repeats(_ gaps: HealthReadGaps) -> Bool {
        last.withLock { last in
            defer { last = gaps }
            return last == gaps
        }
    }
}
