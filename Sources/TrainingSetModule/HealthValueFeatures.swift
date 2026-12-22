import Foundation

extension TrainingExample {
    /// One Health value before an hour and how far it stands from the person's usual
    /// (``HealthBaselines``).
    public struct HealthValueFeatures: Hashable, Sendable {
        /// The value.
        public let value: Double
        /// The value less the person's usual, so negative when it is below it, or `nil` when there
        /// is no usual yet.
        public let fromUsual: Double?

        /// One value's features, as given.
        ///
        /// - Parameters:
        ///   - value: The value.
        ///   - fromUsual: The value less the usual, or `nil`.
        public init(value: Double, fromUsual: Double?) {
            self.value = value
            self.fromUsual = fromUsual
        }

        /// The features of `value` against `usual`, or `nil` when there is no value.
        init?(_ value: Double?, usual: Double?) {
            guard let value else { return nil }
            self.init(value: value, fromUsual: usual.map { value - $0 })
        }
    }
}
