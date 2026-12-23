import BarometerService
import Foundation

/// One stretch of time a person can select on the history's line charts: when it starts and ends,
/// each source's pressure in it and the change over the three hours before, each weather condition's
/// value in it, the migraines that
/// started in it, and whether a line breaks in it.
///
/// ``PressureMoments`` makes them; see it for how a stretch is cut and what each value means.
public struct PressureMoment: Hashable, Sendable {
    /// When the moment starts and how long it lasts: a bucket of the widest timeline.
    public let interval: DateInterval
    /// Each timeline's pressure in the moment, in the order the timelines were given.
    public let readings: [Reading]
    /// Each weather condition's value in the moment, in the order its timelines were given.
    public let conditions: [ConditionReading]
    /// When each migraine that started in the moment started, oldest first.
    public let migraines: [Date]
    /// Whether a line starts or ends at a gap in the moment: a point in it is the first of a
    /// segment after a gap, or the last of one before a gap.
    public let isGapEdge: Bool

    /// The haptic the moment calls for when a finger slides into it: ``Feedback/impact`` when a
    /// migraine started in it or a line breaks in it, ``Feedback/selection`` otherwise.
    public var feedback: Feedback {
        migraines.isEmpty && !isGapEdge ? .selection : .impact
    }

    /// Whether the moment is in the forecast: a forecast's line
    /// (``/BarometerService/PressureSource/forecast``), the pressure's or a condition's, has a value
    /// in it. A forecast's line starts where the weather's stops, so such a moment is still to come.
    public var isForecast: Bool {
        readings.contains { $0.source == .forecast && $0.pressure != nil }
            || conditions.contains { $0.source == .forecast && $0.value != nil }
    }
}

extension PressureMoment {
    /// One timeline's pressure in a moment.
    public struct Reading: Hashable, Sendable {
        /// The source the timeline follows.
        public let source: PressureSource
        /// The mean of the timeline's points in the moment, in the timeline's unit, or `nil` when
        /// the timeline has none there.
        public let pressure: Measurement<UnitPressure>?
        /// The pressure in the moment less the pressure in the moment three hours earlier, in the
        /// timeline's unit, or `nil` when either has no point or a moment lasts longer than three
        /// hours.
        public let threeHourChange: Measurement<UnitPressure>?
    }
}

extension PressureMoment {
    /// One condition's timeline's value in a moment.
    public struct ConditionReading: Hashable, Sendable {
        /// The condition the timeline follows, and the unit of its values.
        public let condition: ConditionTimeline.Condition
        /// The source the timeline follows: the weather source, or its forecast.
        public let source: PressureSource
        /// The mean of the timeline's points in the moment, in the condition's unit, or `nil` when
        /// the timeline has none there.
        public let value: Double?
    }
}

extension PressureMoment {
    /// The haptic a moment calls for, which a screen plays as its platform's feedback of that name.
    public enum Feedback: Hashable, Sendable {
        /// A light tick: the finger moved into another moment.
        case selection
        /// A stronger tap: the finger moved into a moment that holds a migraine or a break in a line.
        case impact
    }
}
