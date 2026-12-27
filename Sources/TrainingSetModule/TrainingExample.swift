import Foundation

/// One hour of the history as the migraine model learns from it: the weather features known at the
/// hour, and whether a migraine started in the hours after it.
public struct TrainingExample: Hashable, Sendable {
    /// The whole hour the example is for.
    public let hour: Date
    /// The weather features known at ``hour``.
    public let features: Features
    /// Whether a logged migraine started after ``hour`` and no later than the training set's
    /// ``TrainingSet/horizonInHours`` after it.
    public let label: Bool
    /// How much the example counts in a fit, against 1 for an ordinary hour, above 0.
    public let weight: Double

    /// An example of `features` at `hour`, labelled `label`.
    ///
    /// - Parameters:
    ///   - hour: The whole hour the example is for.
    ///   - features: The weather features known at the hour.
    ///   - label: Whether a migraine started within the horizon after the hour.
    ///   - weight: How much the example counts in a fit, above 0; 1 unless given.
    public init(hour: Date, features: Features, label: Bool, weight: Double = 1) {
        self.hour = hour
        self.features = features
        self.label = label
        self.weight = weight
    }
}
