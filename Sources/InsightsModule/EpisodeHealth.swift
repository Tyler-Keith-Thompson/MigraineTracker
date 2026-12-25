import MigraineLog
import TrainingSetModule

// The figures a prediction at the episode's hour could have read, from the training example at that
// hour, so each usual is HealthBaselines' or HealthSleepFeatures' own: worked out from the days
// before the episode alone, never moved by the episode's day or anything after it. Only the triggers
// Health measures something near: for stress the heart at rest and the sleep, as Health records no
// stress itself; for poor sleep the night in detail. Rejected: the other triggers (alcohol,
// caffeine, a skipped meal and a period have Health data too, and come next), and a reading of
// Health of its own around each episode, which would give a usual worked out another way than the
// one the patterns compare with.
/// The Health figures before one episode that bear on what the person noted before it: for stress
/// the heart rate variability, the resting heart rate and the main sleep; for poor sleep the main
/// sleep, its deep sleep and time awake, and when it began and ended against when it usually does.
///
/// A figure Health holds nothing for is left out, never read as 0, and a usual is given only where
/// the features hold one.
public struct EpisodeHealth: Hashable, Sendable {
    /// What the person noted that the figures bear on: stress or poor sleep, or both, in the order of
    /// `Trigger.allCases`.
    public let noted: [Trigger]
    /// The figures, each once, in the order of ``HealthFigure/Measure/allCases``.
    public let figures: [HealthFigure]

    /// The figures as given.
    ///
    /// - Parameters:
    ///   - noted: What the person noted that the figures bear on.
    ///   - figures: The figures.
    public init(noted: [Trigger], figures: [HealthFigure]) {
        self.noted = noted
        self.figures = figures
    }

    /// The figures `health` gives that bear on `triggers`, or `nil` when the person noted neither
    /// stress nor poor sleep or Health holds none of the figures.
    ///
    /// - Parameters:
    ///   - triggers: What the person noted before the episode.
    ///   - health: The Health features at the episode's hour.
    /// - Complexity: O(1).
    public init?(noted triggers: Set<Trigger>, health: TrainingExample.HealthFeatures) {
        let noted = Trigger.allCases.filter { triggers.contains($0) && !HealthFigure.Measure.measures(for: $0).isEmpty }
        let measures = Set(noted.flatMap(HealthFigure.Measure.measures(for:)))
        let figures = HealthFigure.Measure.allCases.filter(measures.contains).compactMap { HealthFigure($0, in: health) }
        guard !figures.isEmpty else { return nil }
        self.init(noted: noted, figures: figures)
    }
}

/// One Health figure before an episode, with the person's usual where there is one.
public struct HealthFigure: Hashable, Sendable {
    /// What a figure measures, each in its own unit.
    public enum Measure: Hashable, Sendable, CaseIterable {
        /// The heart rate variability (SDNN), the latest in the day before, in milliseconds.
        case heartRateVariability
        /// The resting heart rate, the latest in the day before, in beats a minute.
        case restingHeartRate
        /// The hours asleep in the main sleep before.
        case sleep
        /// The hours of deep sleep in the main sleep.
        case deepSleep
        /// The hours awake within the main sleep.
        case awake
        /// How many hours after the usual bedtime the night began, negative when earlier.
        case bedtime
        /// How many hours after the usual wake time the night ended, negative when earlier.
        case wakeTime

        /// The measures that bear on `trigger`: none for a trigger Health measures nothing near.
        static func measures(for trigger: Trigger) -> [Measure] {
            switch trigger {
            case .stress: [.heartRateVariability, .restingHeartRate, .sleep]
            case .poorSleep: [.sleep, .deepSleep, .awake, .bedtime, .wakeTime]
            default: []
            }
        }
    }

    /// What it measures.
    public let measure: Measure
    /// Its value, in the measure's unit; for ``Measure/bedtime`` and ``Measure/wakeTime`` the hours
    /// from the usual.
    public let value: Double
    /// The person's usual, in the same unit, or `nil` without one; always `nil` for
    /// ``Measure/bedtime`` and ``Measure/wakeTime``, whose value is already against it.
    public let usual: Double?

    /// A figure as given.
    ///
    /// - Parameters:
    ///   - measure: What it measures.
    ///   - value: Its value, in the measure's unit.
    ///   - usual: The person's usual, or `nil` without one.
    public init(measure: Measure, value: Double, usual: Double?) {
        self.measure = measure
        self.value = value
        self.usual = usual
    }

    /// The figure of `measure` `health` gives, or `nil` when it holds none (or none that is finite).
    init?(_ measure: Measure, in health: TrainingExample.HealthFeatures) {
        let (value, usual): (Double?, Double?) = switch measure {
        case .heartRateVariability: (health.heartRateVariability?.level, health.baselines.heartRateVariability)
        case .restingHeartRate: (health.restingHeartRate?.level, health.baselines.restingHeartRate)
        case .sleep: (health.sleepHours, nil)
        case .deepSleep: Self.deepSleep(health.sleep)
        case .awake: (health.sleep.awakeHours, nil)
        case .bedtime: (health.sleep.bedtimeFromUsual, nil)
        case .wakeTime: (health.sleep.wakeTimeFromUsual, nil)
        }
        guard let value, value.isFinite else { return nil }
        self.init(measure: measure, value: value, usual: usual.flatMap { $0.isFinite ? $0 : nil })
    }

    // The usual is the night read at noon's against the nights before, so beside it the deep sleep of
    // that same night, the usual and the difference added, rather than of the main sleep at the hour,
    // which a nap after noon could make another.
    /// The deep sleep and its usual: the noon night's beside the usual where both are known, else
    /// the main sleep's alone.
    private static func deepSleep(_ sleep: TrainingExample.HealthSleepFeatures) -> (Double?, Double?) {
        guard let usual = sleep.usualDeepSleepHours, let fromUsual = sleep.deepSleepFromUsual else {
            return (sleep.deepSleepHours, nil)
        }
        return (usual + fromUsual, usual)
    }
}
