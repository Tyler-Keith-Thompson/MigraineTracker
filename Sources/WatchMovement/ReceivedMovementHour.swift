import Foundation

// Apart from MovementHour, which the watch makes and sends: when an hour arrived is the iPhone's to
// say, so nothing that travels carries it. The predictions need it, as an hour arrives only once the
// person opens the watch app again, often to log a migraine: an hour counted before it arrived would
// tell a model that the app was opened later, which no prediction made at the time could know.
/// An hour of the watch's movement as the iPhone holds it: the hour, and when it arrived.
public struct ReceivedMovementHour: Hashable, Sendable, Codable {
    /// The hour the watch sent.
    public let hour: MovementHour
    /// When the iPhone received it, by the iPhone's clock.
    public let receivedAt: Date

    /// `hour`, received at `receivedAt`.
    ///
    /// - Parameters:
    ///   - hour: The hour the watch sent.
    ///   - receivedAt: When the iPhone received it.
    public init(hour: MovementHour, receivedAt: Date) {
        self.hour = hour
        self.receivedAt = receivedAt
    }
}
