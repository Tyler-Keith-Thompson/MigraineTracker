import BarometerService
import Foundation
import PressureHistory
import PressureUnits

/// One weather condition, or the air quality index, over time, as a line chart draws it: the mean value in each stretch of
/// time that held one, oldest first, broken where a stretch between two held none.
///
/// Only the readings of one source, the weather source's unless it is the forecast's line
/// (``init(forecast:continuing:after:through:)``), that carry the condition, or the air quality, count; an hour the
/// history summed up holds the barometer's pressure alone, and a reading another supersedes
/// (``/BarometerService/PressureReading/supersedes(_:)``) doesn't count. The buckets are a ``PressureTimeline``'s: aligned to
/// the reference date, as wide as the shortest of its widths that keeps the line to at most
/// ``PressureTimeline/maximumPointCount`` points and never under an hour, the weather's spacing. So
/// the condition's line and the weather's pressure line over the same readings share their buckets.
/// Each bucket that holds a value becomes a ``Point`` at the bucket's start, at the mean of its
/// values in the condition's unit, and a bucket with none between two that have one ends a segment.
///
/// A temperature outside -100 °C through 100 °C, a humidity outside 0 through 100 percent, or an
/// air quality index outside 0 through 1,000 is damaged and doesn't count, nor does a value that
/// isn't a number.
///
/// ```swift
/// let timeline = ConditionTimeline(entries: week, condition: .temperature(.fahrenheit))
/// // timeline.bucketWidth == 3_600: a week of hours is 168 points, within 500
/// ```
public struct ConditionTimeline: Hashable, Sendable {
    /// The condition the line follows, and the unit its values are in.
    public let condition: Condition
    /// The source whose readings the line follows: ``/BarometerService/PressureSource/weather``, or
    /// ``/BarometerService/PressureSource/forecast`` for the forecast's line.
    public let source: PressureSource
    /// How many seconds of the history each point stands for; an hour when no value counted.
    public let bucketWidth: TimeInterval
    /// The runs of points in adjacent buckets, oldest first, each holding at least one point; none
    /// when no value counted.
    public let segments: [Segment]
    /// The lowest and the highest point's value, in the condition's unit, or `nil` when no value
    /// counted.
    public let valueRange: ClosedRange<Double>?

    /// The timeline of `condition` among the weather source's readings in `entries`.
    ///
    /// - Parameters:
    ///   - entries: The history's entries from any source, in any order.
    ///   - condition: The condition to follow, and the unit to give its values in.
    /// - Complexity: O(*n* + *p* log *p*) for *n* entries and *p* points, at most
    ///   ``PressureTimeline/maximumPointCount``.
    public init(entries: some Sequence<PressureHistoryEntry>, condition: Condition) {
        self.init(entries: entries, condition: condition, source: .weather)
    }

    /// The timeline of `condition` among the readings of `source` in `entries`.
    ///
    /// - Parameters:
    ///   - entries: The entries from any source, in any order.
    ///   - condition: The condition to follow, and the unit to give its values in.
    ///   - source: The source whose readings count.
    /// - Complexity: O(*n* + *p* log *p*) for *n* entries and *p* points, at most
    ///   ``PressureTimeline/maximumPointCount``.
    init(entries: some Sequence<PressureHistoryEntry>, condition: Condition, source: PressureSource) {
        let samples = entries.removingSuperseded().compactMap { $0.sample(of: condition, from: source) }
        self.condition = condition
        self.source = source
        guard let earliest = samples.map(\.time).min(), let latest = samples.map(\.time).max() else {
            bucketWidth = Self.spacing
            segments = []
            valueRange = nil
            return
        }
        let width = PressureTimeline.bucketWidth(from: earliest, to: latest, atLeast: Self.spacing)
        let totals = samples.reduce(into: [Double: [Double]]()) { totals, sample in
            totals[(sample.time.timeIntervalSinceReferenceDate / width).rounded(.down), default: []].append(sample.value)
        }
        let points = totals.keys.sorted().map { bucket in
            // Keys come from the totals themselves, so the lookup always finds values.
            let values = totals[bucket, default: []]
            return Point(time: Date(timeIntervalSinceReferenceDate: bucket * width), value: values.reduce(0, +) / Double(values.count))
        }
        bucketWidth = width
        segments = points.runs(width: width).map(Segment.init(points:))
        let values = points.map(\.value)
        // At least one sample counted, so there is at least one point and both ends exist.
        if let lowest = values.min(), let highest = values.max() {
            valueRange = lowest ... highest
        } else {
            valueRange = nil
        }
    }

    /// The shortest stretch a point stands for: an hour, as the weather source reports hourly.
    static let spacing = TimeInterval(60 * 60)
}

extension ConditionTimeline {
    /// A weather condition a timeline can follow, with the unit its values are in.
    public enum Condition: Hashable, Sendable {
        /// The air temperature two meters above the ground, in the unit given.
        case temperature(TemperatureUnit)
        /// The relative humidity two meters above the ground, in percent.
        case relativeHumidity
        /// The US Air Quality Index, from 0 up, of the air quality the weather readings carry.
        case usAirQualityIndex
    }

    /// One point of a condition's timeline: the mean value over one bucket of time.
    public struct Point: Hashable, Sendable {
        /// When the bucket starts.
        public let time: Date
        /// The mean of the bucket's values, in the condition's unit.
        public let value: Double
    }

    /// A run of a timeline's points in adjacent buckets, which a chart joins with one line.
    public struct Segment: Hashable, Sendable {
        /// The points, oldest first, each a bucket after the one before it.
        public let points: [Point]
    }
}

/// One reading's value of a condition and when it was taken.
private struct ConditionSample {
    let time: Date
    let value: Double
}

extension PressureHistoryEntry {
    // Only readings carry conditions and air quality: the history sums up only the barometer's
    // hours.
    /// The entry's value of `condition`, in its unit, or `nil` when the entry isn't a reading of
    /// `source`, carries no value of it, or carries a damaged one.
    fileprivate func sample(of condition: ConditionTimeline.Condition, from source: PressureSource) -> ConditionSample? {
        guard case .reading(let reading) = self, reading.source == source else {
            return nil
        }
        let value: Double? = switch condition {
        case .temperature(let unit):
            reading.conditions?.temperature.flatMap { temperature in
                ConditionTimeline.countedTemperatures.contains(temperature.converted(to: .celsius).value)
                    ? temperature.converted(to: unit.dimension).value
                    : nil
            }
        case .relativeHumidity:
            reading.conditions?.relativeHumidity.flatMap { ConditionTimeline.countedHumidities.contains($0) ? $0 : nil }
        case .usAirQualityIndex:
            reading.airQuality?.usAirQualityIndex.flatMap { ConditionTimeline.countedAirQualityIndices.contains($0) ? $0 : nil }
        }
        return value.map { ConditionSample(time: timestamp, value: $0) }
    }
}

extension ConditionTimeline {
    // The same bounds as the training set's, written again here rather than shared: the two modules
    // know nothing of each other. Wide of anything measured at the surface (-89 °C to 57 °C), so no
    // real value is dropped. A range holds no NaN.
    /// The temperatures, in degrees Celsius, a reading may have and count.
    static let countedTemperatures: ClosedRange<Double> = -100 ... 100
    /// The relative humidities, in percent, a reading may have and count.
    static let countedHumidities: ClosedRange<Double> = 0 ... 100
    // The EPA's scale ends at 500, but a model can pass it in the worst smoke.
    /// The US Air Quality Indices a reading may have and count.
    static let countedAirQualityIndices: ClosedRange<Double> = 0 ... 1_000
}
