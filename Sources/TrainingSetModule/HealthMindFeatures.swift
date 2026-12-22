import Foundation
import HealthService

extension TrainingExample {
    // The State of Mind's groups count against the logs the person made, so a day without a log says
    // nothing (missing) while a day logged without a tense label says no tension (0). Each group is
    // read from the logs themselves, so it is missing exactly when they are. The headphones'
    // sound level beside the surroundings', as loud sound is a trigger the literature names whichever
    // way it reaches the ear.
    /// The person's mind before an hour: their mindfulness, the State of Mind they logged, in
    /// groups of labels and associations, and the sound in their headphones.
    ///
    /// Each is `nil` when Health holds nothing for it in the 24 hours up to the hour.
    public struct HealthMindFeatures: Hashable, Sendable {
        /// The minutes of mindfulness that ended in the 24 hours up to the hour.
        public let mindfulMinutes: Double?
        /// The State of Mind logs with a tense label (stressed, anxious, worried, overwhelmed,
        /// scared) in the 24 hours up to the hour: 0 when the person logged their State of Mind then
        /// without one, `nil` when they logged none.
        public let tense: Int?
        /// The logs with an irritable label (angry, annoyed, irritated, frustrated), counted as
        /// ``tense`` is.
        public let irritable: Int?
        /// The logs with a low label (sad, drained, discouraged, hopeless, lonely, disappointed),
        /// counted as ``tense`` is.
        public let low: Int?
        /// The logs with a relaxed label (calm, peaceful, relieved, content), counted as ``tense``
        /// is.
        public let relaxed: Int?
        /// The logs about work (work, tasks, money, education), counted as ``tense`` is.
        public let aboutWork: Int?
        /// The logs about health, counted as ``tense`` is.
        public let aboutHealth: Int?
        /// The mean sound level of the person's headphones in the 24 hours up to the hour, in
        /// A-weighted decibels, each hour weighed the same.
        public let headphoneAudioExposure: Double?

        /// The mind's features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - mindfulMinutes: The minutes of mindfulness in the day before.
        ///   - tense: The logs with a tense label.
        ///   - irritable: The logs with an irritable label.
        ///   - low: The logs with a low label.
        ///   - relaxed: The logs with a relaxed label.
        ///   - aboutWork: The logs about work.
        ///   - aboutHealth: The logs about health.
        ///   - headphoneAudioExposure: The headphones' mean sound level in the day before.
        public init(
            mindfulMinutes: Double? = nil,
            tense: Int? = nil,
            irritable: Int? = nil,
            low: Int? = nil,
            relaxed: Int? = nil,
            aboutWork: Int? = nil,
            aboutHealth: Int? = nil,
            headphoneAudioExposure: Double? = nil
        ) {
            self.mindfulMinutes = mindfulMinutes
            self.tense = tense
            self.irritable = irritable
            self.low = low
            self.relaxed = relaxed
            self.aboutWork = aboutWork
            self.aboutHealth = aboutHealth
            self.headphoneAudioExposure = headphoneAudioExposure
        }

        /// The features `levels` gives at `time`.
        init(levels: HealthLevels, at time: TimeInterval) {
            func window(_ type: HealthDataType) -> Range<Int> {
                levels[type].window(after: time - Self.day, through: time)
            }
            let logged = !window(.stateOfMind).isEmpty
            func count(_ group: StateOfMindGroup) -> Int? {
                logged ? levels[group].window(after: time - Self.day, through: time).count : nil
            }
            self.init(
                mindfulMinutes: levels[.mindfulSession].sum(of: window(.mindfulSession)),
                tense: count(.tense),
                irritable: count(.irritable),
                low: count(.low),
                relaxed: count(.relaxed),
                aboutWork: count(.aboutWork),
                aboutHealth: count(.aboutHealth),
                headphoneAudioExposure: levels[.headphoneAudioExposure].mean(of: window(.headphoneAudioExposure))
            )
        }

        /// The seconds in a day.
        private static let day: TimeInterval = 24 * 60 * 60
    }
}
