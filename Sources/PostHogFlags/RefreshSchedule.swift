import Clocks
import Foundation

/// When a running ``PostHogVendor`` next asks for the flags, and for whom.
struct RefreshSchedule: Sendable {
    /// The identifier the flags were last asked for under, and when they are next due.
    private var next: (anonymousID: UUID, due: AnyClock<Duration>.Instant)?

    /// Whether the flags have been asked for since the person last started sharing.
    var isSharing: Bool {
        next != nil
    }

    /// Whether the flags are due for `anonymousID` at `now`: never asked for since the person
    /// started sharing, asked for under another identifier, or due by now.
    func isDue(for anonymousID: UUID, at now: AnyClock<Duration>.Instant) -> Bool {
        guard let next else {
            return true
        }
        return next.anonymousID != anonymousID || next.due <= now
    }

    /// Records that the flags were asked for under `anonymousID`, next due at `due`.
    mutating func evaluated(for anonymousID: UUID, next due: AnyClock<Duration>.Instant) {
        next = (anonymousID, due)
    }
}
