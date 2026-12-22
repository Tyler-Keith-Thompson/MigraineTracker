import Foundation
import HealthService

extension TrainingExample {
    // Whether a kind is tracked is read from the 60 days before, as the menstrual flow's is, so a
    // person who never records a test or a contraceptive has none of these rather than a "no" the
    // model would read as one; and each answers from what started by the hour alone. A test is
    // positive for the 2 days after it, as ovulation follows a surge within a day or two and the
    // estrogen drop after it is a trigger the literature names. Rejected: a contraceptive's type
    // (seven types, each a weight, for a person who uses one), the days since ovulation (a test
    // isn't taken every cycle).
    /// The person's cycle before an hour, beside the menstrual flow ``HealthFeatures`` reads: an
    /// ovulation test, the cervical mucus, spotting, a contraceptive, a pregnancy, lactation and
    /// sexual activity.
    ///
    /// Each is `nil` when Health holds nothing for it in the span it reads.
    public struct HealthCycleFeatures: Hashable, Sendable {
        /// Whether an ovulation test was positive (a luteinizing hormone surge) in the 2 days up to
        /// the hour, once the person keeps track: `nil` unless a test result of any kind started in
        /// the 60 days before those 2.
        public let ovulationTestPositive: Bool?
        /// The latest cervical mucus quality in the 24 hours up to the hour, from 1 dry to 5 egg
        /// white.
        public let cervicalMucusQuality: Double?
        /// The spotting between periods noted in the 24 hours up to the hour.
        public let intermenstrualBleeding: Int?
        /// Whether the person was on a contraceptive at the hour, of any type: a record of one that
        /// started by the hour runs to it or after; `nil` unless one ran in the 60 days up to it.
        public let contraceptive: Bool?
        /// Whether the person was pregnant at the hour, read as ``contraceptive`` is.
        public let pregnant: Bool?
        /// Whether the person was lactating at the hour, read as ``contraceptive`` is.
        public let lactating: Bool?
        /// The sexual activity noted in the 24 hours up to the hour.
        public let sexualActivity: Int?

        /// The cycle's features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - ovulationTestPositive: Whether an ovulation test was positive in the 2 days before.
        ///   - cervicalMucusQuality: The latest cervical mucus quality in the day before.
        ///   - intermenstrualBleeding: The spotting noted in the day before.
        ///   - contraceptive: Whether the person was on a contraceptive.
        ///   - pregnant: Whether the person was pregnant.
        ///   - lactating: Whether the person was lactating.
        ///   - sexualActivity: The sexual activity noted in the day before.
        public init(
            ovulationTestPositive: Bool? = nil,
            cervicalMucusQuality: Double? = nil,
            intermenstrualBleeding: Int? = nil,
            contraceptive: Bool? = nil,
            pregnant: Bool? = nil,
            lactating: Bool? = nil,
            sexualActivity: Int? = nil
        ) {
            self.ovulationTestPositive = ovulationTestPositive
            self.cervicalMucusQuality = cervicalMucusQuality
            self.intermenstrualBleeding = intermenstrualBleeding
            self.contraceptive = contraceptive
            self.pregnant = pregnant
            self.lactating = lactating
            self.sexualActivity = sexualActivity
        }

        /// The features `levels` gives at `time`.
        init(levels: HealthLevels, at time: TimeInterval) {
            func dayWindow(_ series: HealthSeries) -> Range<Int> {
                series.window(after: time - Self.day, through: time)
            }
            let tests = levels[.ovulationTestResult]
            let positiveSpanStart = time - Self.positiveTestSpan
            let tracksTests = !tests.window(after: positiveSpanStart - Self.trackingSpan, through: positiveSpanStart).isEmpty
            func under(_ type: HealthDataType) -> Bool? {
                guard let end = levels[type].latestEnd(countingBy: time), end > time - Self.trackingSpan else { return nil }
                return end >= time
            }
            let mucus = levels[.cervicalMucusQuality]
            self.init(
                ovulationTestPositive: tracksTests ? tests.holdsPositive(tests.window(after: positiveSpanStart, through: time)) : nil,
                cervicalMucusQuality: mucus.latest(in: dayWindow(mucus)),
                intermenstrualBleeding: levels[.intermenstrualBleeding].count(of: dayWindow(levels[.intermenstrualBleeding])),
                contraceptive: under(.contraceptive),
                pregnant: under(.pregnancy),
                lactating: under(.lactation),
                sexualActivity: levels[.sexualActivity].count(of: dayWindow(levels[.sexualActivity]))
            )
        }

        /// The seconds in a day.
        private static let day: TimeInterval = 24 * 60 * 60
        /// How long after it a positive ovulation test counts: 2 days.
        private static let positiveTestSpan: TimeInterval = 2 * day
        /// How far back a record says the person keeps track of a kind: 60 days.
        private static let trackingSpan: TimeInterval = 60 * day
    }
}
