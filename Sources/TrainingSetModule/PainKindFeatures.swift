import Foundation

extension TrainingExample {
    /// The entries of one kind of pain before an hour, as ``LogFeatures`` holds them.
    public struct PainKindFeatures: Hashable, Sendable {
        /// How many started in the 24 hours up to the hour.
        public let lastDay: Int
        /// How many started in the 7 days up to the hour.
        public let lastWeek: Int
        /// How many hours before the hour the latest started, 168 (7 days) at most, and 168 when
        /// none has.
        public let hoursSinceLatest: Double

        /// The features given.
        ///
        /// - Parameters:
        ///   - lastDay: How many entries started in the 24 hours up to the hour.
        ///   - lastWeek: How many started in the 7 days up to it.
        ///   - hoursSinceLatest: How many hours before it the latest started, 168 at most.
        public init(lastDay: Int, lastWeek: Int, hoursSinceLatest: Double) {
            self.lastDay = lastDay
            self.lastWeek = lastWeek
            self.hoursSinceLatest = hoursSinceLatest
        }

        /// The features at `hour` of what started at `starts`, none after it, in rising order.
        init(starts: [Date], at hour: Date) {
            let hoursSince = starts.map { hour.timeIntervalSince($0) / (60 * 60) }
            self.init(
                lastDay: hoursSince.count { $0 < 24 },
                lastWeek: hoursSince.count { $0 < LogFeatures.weekInHours },
                hoursSinceLatest: min(hoursSince.last ?? LogFeatures.weekInHours, LogFeatures.weekInHours)
            )
        }
    }
}
