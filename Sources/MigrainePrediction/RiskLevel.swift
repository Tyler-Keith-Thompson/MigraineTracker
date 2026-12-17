/// How likely a migraine is to start in the next 24 hours, in three steps.
///
/// The model's probability falls in a level by two cut points: below 0.5 is ``low``, from 0.5 to
/// below 0.75 is ``moderate``, and 0.75 and above is ``high``.
public enum RiskLevel: String, CaseIterable, Hashable, Sendable, Codable {
    // The raw values travel to the watch (WatchTransfer's PressureReport) and are kept in the stored
    // model: never rename them.
    /// The pressure looks like the hours that weren't followed by a migraine.
    case low
    /// The pressure looks a little more like the hours before a migraine than the ones that weren't.
    case moderate
    /// The pressure looks like the hours before a migraine.
    case high

    // The model weighs each label as a whole equally (LogisticRegression), so 0.5 is where an hour
    // looks as much like the hours before a migraine as the ones that weren't; that is where the
    // risk stops being low. Rejected: cut points from the base rate of migraine hours, which class
    // weighting has already taken out of the probability.
    /// The probability where ``moderate`` begins.
    public static let moderateFrom = 0.5
    /// The probability where ``high`` begins.
    public static let highFrom = 0.75

    /// The level `probability` falls in.
    ///
    /// - Parameter probability: A probability from 0 to 1; one that isn't a number counts as 0.
    public init(probability: Double) {
        self = if probability >= Self.highFrom {
            .high
        } else if probability >= Self.moderateFrom {
            .moderate
        } else {
            .low
        }
    }
}
