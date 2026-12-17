extension TrainingSet {
    /// The label horizon given was below one hour.
    public struct NonPositiveHorizon: Error, Hashable, Sendable {
        /// The error.
        public init() {}
    }
}
