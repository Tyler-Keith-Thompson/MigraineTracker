import Foundation

// The hour's figures rather than its samples: the watch records 50 a second, 180,000 an hour, which
// neither the transfer to the iPhone nor the model has a use for. The movement is ENMO (the
// Euclidean norm minus one, negatives as zero), the usual measure of wrist movement in the
// literature (van Hees 2013), as it needs no filter and reads zero for a watch lying still.
/// How much the watch moved over one whole hour of UTC, worked out from its accelerometer.
public struct MovementHour: Hashable, Sendable, Codable {
    /// The start of the hour, a whole hour of UTC.
    public let start: Date
    /// How many of the hour's seconds the accelerometer recorded, up to 3,600.
    public let recordedSeconds: Int
    /// The mean movement over the time recorded, in thousandths of the earth's gravity: how far the
    /// size of the acceleration stood above gravity's own, a size below it counted as none.
    public let meanMovement: Double
    /// How many of the hour's minutes the watch lay still in: those whose acceleration varied in
    /// size by a standard deviation under 13 thousandths of gravity.
    public let stillMinutes: Int
    /// Whether the watch looks worn: it moved in one of the minutes recorded, as one on its charger
    /// doesn't.
    public let isWorn: Bool

    /// An hour of movement, as given.
    ///
    /// - Parameters:
    ///   - start: The start of the hour, a whole hour of UTC.
    ///   - recordedSeconds: How many of its seconds were recorded.
    ///   - meanMovement: The mean movement, in thousandths of gravity.
    ///   - stillMinutes: How many of its minutes the watch lay still in.
    ///   - isWorn: Whether the watch looks worn.
    public init(start: Date, recordedSeconds: Int, meanMovement: Double, stillMinutes: Int, isWorn: Bool) {
        self.start = start
        self.recordedSeconds = recordedSeconds
        self.meanMovement = meanMovement
        self.stillMinutes = stillMinutes
        self.isWorn = isWorn
    }

    /// How long an hour lasts, in seconds.
    public static let duration: TimeInterval = 60 * 60

    /// The start of the whole hour of UTC that `date` falls in.
    ///
    /// - Parameter date: Any time.
    /// - Returns: `date` itself when it is a whole hour.
    public static func start(holding date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / duration).rounded(.down) * duration)
    }
}
