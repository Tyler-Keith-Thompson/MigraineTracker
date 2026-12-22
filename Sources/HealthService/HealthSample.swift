import Foundation

/// One value of a kind of Health data and the time it covers.
///
/// A quantity (steps, the resting heart rate) comes as one sample an hour: the hour's total, or
/// its mean for a quantity that isn't summed, from the hour's start to its end. Sleep, menstrual
/// flow and a symptom come as the time each record covers, and a State of Mind log as the moment
/// it was logged, with the groups of labels and associations it carries.
public struct HealthSample: Hashable, Sendable {
    /// When the time the sample covers began.
    public let start: Date
    /// When it ended; the same as ``start`` for a moment.
    public let end: Date
    /// The value, in its kind's unit (``HealthDataType``).
    public let value: Double
    /// The groups of labels and associations a State of Mind log carries; empty for any other
    /// kind's sample.
    public let stateOfMindGroups: Set<StateOfMindGroup>

    /// A sample with every field given, carrying no State of Mind group unless given.
    ///
    /// - Parameters:
    ///   - start: When the time it covers began.
    ///   - end: When it ended.
    ///   - value: The value, in its kind's unit.
    ///   - stateOfMindGroups: The groups a State of Mind log carries.
    public init(start: Date, end: Date, value: Double, stateOfMindGroups: Set<StateOfMindGroup> = []) {
        self.start = start
        self.end = end
        self.value = value
        self.stateOfMindGroups = stateOfMindGroups
    }
}
