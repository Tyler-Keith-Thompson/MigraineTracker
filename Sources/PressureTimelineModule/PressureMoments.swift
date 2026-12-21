import BarometerService
import Foundation

/// The moments a person can select on the history's line charts, shared by every chart so they all
/// select the same one: buckets of the widest timeline's ``PressureTimeline/bucketWidth``, from the
/// one holding the earliest point or migraine to the one holding the latest.
///
/// Only timelines with a point count towards the width and the span, a condition's
/// (``ConditionTimeline``) as a pressure's do. A condition's value in a moment is the mean of its
/// points that start in it, as a narrower pressure line's is; it has no change. Each moment starts on a whole
/// number of widths from the reference date, as the timelines' buckets do, so a moment of the widest
/// timeline holds exactly its one point there. A narrower timeline's pressure in a moment is the mean
/// of its points that start in it, each standing for the same stretch of time, so it is the average
/// over the time the moment held a reading. Its change over three hours is that pressure less the
/// one in the moment three hours earlier (which needn't be a moment of the grid); a moment longer
/// than three hours has none, since it would overlap the one it is measured from. The forecast's
/// line (``/BarometerService/PressureSource/forecast``) continues the weather's, so where it has no
/// point three hours earlier, its change is measured from the weather's pressure then.
///
/// ```swift
/// let moments = PressureMoments(timelines: [weather, barometer], migraines: starts)
/// let moment = moments.moment(at: touched)  // the hour holding `touched`, for hourly weather
/// ```
public struct PressureMoments: Sendable {
    /// How long each moment lasts: the widest ``PressureTimeline/bucketWidth`` among the timelines
    /// with a point, or `nil` when none has one, and so there are no moments.
    public let width: TimeInterval?
    /// From the first moment's start to the last moment's end, or `nil` when there are no moments.
    public let span: DateInterval?
    private let series: [Series]
    private let conditionSeries: [ConditionSeries]
    private let migraines: [Date]

    /// The moments of `timelines` and `conditions`, which hold `migraines`.
    ///
    /// - Parameters:
    ///   - timelines: The pressure lines the moments are cut from, in the order each moment's
    ///     readings take.
    ///   - conditions: The weather conditions' lines the moments are cut from too, in the order each
    ///     moment's conditions take.
    ///   - migraines: When each migraine started, in any order.
    /// - Complexity: O(*p* + *m* log *m*) for *p* points and *m* migraines.
    public init(timelines: [PressureTimeline], conditions: [ConditionTimeline] = [], migraines: [Date]) {
        series = timelines.map(Series.init)
        conditionSeries = conditions.map(ConditionSeries.init)
        self.migraines = migraines.sorted()
        let drawn = timelines.filter { !$0.segments.isEmpty }.map(\.bucketWidth)
            + conditions.filter { !$0.segments.isEmpty }.map(\.bucketWidth)
        let lines = series.map(\.line) + conditionSeries.map(\.line)
        let times = lines.flatMap { [$0.times.first, $0.times.last].compactMap(\.self) }
        guard let width = drawn.max(),
              let earliest = (times + self.migraines).min(),
              let latest = (times + self.migraines).max() else {
            width = nil
            span = nil
            return
        }
        self.width = width
        span = DateInterval(start: earliest.bucketStart(width: width), end: latest.bucketStart(width: width) + width)
    }

    /// The moment holding `date`; the first moment for a date before them all, the last for one after.
    ///
    /// - Parameter date: Any date.
    /// - Returns: The moment, or `nil` when there are no moments.
    /// - Complexity: O(*p* + *m*) for *p* points and *m* migraines.
    public func moment(at date: Date) -> PressureMoment? {
        guard let width, let span else {
            return nil
        }
        // The span ends where the last moment does, so a date at or past it belongs to the last.
        let start = min(max(date, span.start), span.end - width).bucketStart(width: width)
        let interval = DateInterval(start: start, duration: width)
        let earlier = DateInterval(start: start - Self.threeHours, duration: width)
        let weather = self.series.first { $0.source == .weather }
        return PressureMoment(
            interval: interval,
            readings: series.map { series in
                let pressure = series.line.mean(in: interval).map { Measurement(value: $0, unit: series.unit) }
                let before = width <= Self.threeHours ? series.pressure(in: earlier, continuing: weather) : nil
                return PressureMoment.Reading(
                    source: series.source,
                    pressure: pressure,
                    threeHourChange: pressure.flatMap { now in before.map { now - $0 } }
                )
            },
            conditions: conditionSeries.map { series in
                PressureMoment.ConditionReading(condition: series.condition, value: series.line.mean(in: interval))
            },
            migraines: migraines.filter(interval.holds),
            isGapEdge: (series.map(\.line) + conditionSeries.map(\.line)).contains { line in
                zip(line.times, line.edges).contains { time, edge in edge && interval.holds(time) }
            }
        )
    }

    /// How far back a moment's change reaches: three hours.
    static let threeHours: TimeInterval = 3 * 60 * 60
}

extension PressureMoments {
    /// One pressure timeline laid out for searching, with the source and unit of its pressures.
    private struct Series: Sendable {
        let source: PressureSource
        let unit: UnitPressure
        let line: Line

        init(_ timeline: PressureTimeline) {
            source = timeline.source
            unit = timeline.unit.dimension
            line = Line(timeline.segments.map(\.points)) { $0.pressure.value }
        }

        // The forecast's first hours have no forecast three hours before them, as its line starts
        // where the weather's stops; the weather's pressure then is what they changed from.
        /// The mean pressure of the points that start in `interval`, in this series' unit; for the
        /// forecast, the `weather` series' there when the forecast has none. `nil` when neither has
        /// a point there.
        func pressure(in interval: DateInterval, continuing weather: Series?) -> Measurement<UnitPressure>? {
            if let mean = line.mean(in: interval) {
                return Measurement(value: mean, unit: unit)
            }
            guard source == .forecast, let weather, let mean = weather.line.mean(in: interval) else {
                return nil
            }
            return Measurement(value: mean, unit: weather.unit).converted(to: unit)
        }
    }

    /// One condition's timeline laid out for searching, with the condition it follows.
    private struct ConditionSeries: Sendable {
        let condition: ConditionTimeline.Condition
        let line: Line

        init(_ timeline: ConditionTimeline) {
            condition = timeline.condition
            line = Line(timeline.segments.map(\.points)) { $0.value }
        }
    }

    /// A timeline's points laid out for searching: their times in order, their values, and which of
    /// them stand at a gap.
    private struct Line: Sendable {
        let times: [Date]
        let values: [Double]
        let edges: [Bool]

        /// The line of `segments`, each the points of one run, oldest first, each point measuring
        /// `value`.
        init<Point: TimedPoint>(_ segments: [[Point]], value: (Point) -> Double) {
            let points = segments.flatMap(\.self)
            times = points.map(\.time)
            values = points.map(value)
            // A segment's first point follows a gap unless it opens the line, and its last point
            // comes before one unless it closes the line.
            edges = segments.indices.flatMap { index in
                segments[index].indices.map { position in
                    (position == 0 && index > 0)
                        || (position == segments[index].count - 1 && index < segments.count - 1)
                }
            }
        }

        /// The mean of the values of the points that start in `interval`, or `nil` when none does.
        func mean(in interval: DateInterval) -> Double? {
            let inside = zip(times, values).filter { time, _ in interval.holds(time) }.map(\.1)
            guard !inside.isEmpty else {
                return nil
            }
            return inside.reduce(0, +) / Double(inside.count)
        }
    }
}

extension Date {
    /// The start of the bucket of `width` seconds this date falls in, counted from the reference date.
    fileprivate func bucketStart(width: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / width).rounded(.down) * width)
    }
}

extension DateInterval {
    // A filter rather than a binary search: a timeline holds at most 500 points, so a pass over
    // them each frame of a drag costs far less than drawing it, and needs no search of our own or
    // swift-algorithms' `partitioningIndex` for one call.
    /// Whether `date` is at or after the start and before the end: a bucket holds its start but not
    /// the next one's, which `contains(_:)` would.
    fileprivate func holds(_ date: Date) -> Bool {
        start <= date && date < end
    }
}
