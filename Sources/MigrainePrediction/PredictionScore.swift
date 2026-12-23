import Foundation

/// How one day-ahead prediction turned out: right when an entry of its kind started after its hour
/// ended and within a day of the hour's start.
public struct PredictionScore: Hashable, Sendable {
    /// The whole hour the prediction was made at.
    public let hour: Date
    /// Whether an entry of the kind started after its hour and within a day of it.
    public let isRight: Bool

    /// The score of the prediction made at `hour`.
    ///
    /// - Parameters:
    ///   - hour: The whole hour it was made at.
    ///   - isRight: Whether an entry of the kind started after its hour and within a day of it.
    public init(hour: Date, isRight: Bool) {
        self.hour = hour
        self.isRight = isRight
    }
}
