import BarometerService
import Foundation

/// The moments a person can select on the history's line charts, shared by every chart so they all
/// select the same one: buckets of the widest timeline's ``PressureTimeline/bucketWidth``, from the
/// one holding the earliest point or migraine to the one holding the latest.
///
/// Only timelines with a point count towards the width and the span. Each moment starts on a whole
/// number of widths from the reference date, as the timelines' buckets do, so a moment of the widest
/// timeline holds exactly its one point there. A narrower timeline's pressure in a moment is the mean
/// of its points that start in it, each standing for the same stretch of time, so it is the average
/// over the time the moment held a reading. Its change over three hours is that pressure less the
/// one in the moment three hours earlier (which needn't be a moment of the grid); a moment longer
/// than three hours has none, since it would overlap the one it is measured from.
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
    private let migraines: [Date]

    /// The moments of `timelines`, which hold `migraines`.
    ///
    /// - Parameters:
    ///   - timelines: The lines the moments are cut from, in the order each moment's readings take.
    ///   - migraines: When each migraine started, in any order.
    /// - Complexity: O(*p* + *m* log *m*) for *p* points and *m* migraines.
    public init(timelines: [PressureTimeline], migraines: [Date]) {
        series = timelines.map(Series.init)
        self.migraines = migraines.sorted()
        let drawn = timelines.filter { !$0.segments.isEmpty }
        let times = series.flatMap { [$0.times.first, $0.times.last].compactMap(\.self) }
        guard let width = drawn.map(\.bucketWidth).max(),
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
        return PressureMoment(
            interval: interval,
            readings: series.map { series in
                let pressure = series.mean(in: interval)
                let before = width <= Self.threeHours ? series.mean(in: earlier) : nil
                return PressureMoment.Reading(
                    source: series.source,
                    pressure: pressure,
                    threeHourChange: pressure.flatMap { now in before.map { now - $0 } }
                )
            },
            migraines: migraines.filter(interval.holds),
            isGapEdge: series.contains { series in
                zip(series.times, series.edges).contains { time, edge in edge && interval.holds(time) }
            }
        )
    }

    /// How far back a moment's change reaches: three hours.
    static let threeHours: TimeInterval = 3 * 60 * 60
}

extension PressureMoments {
    /// One timeline's points laid out for searching: their times in order, their pressures, and
    /// which of them stand at a gap.
    private struct Series: Sendable {
        let source: PressureSource
        let unit: UnitPressure
        let times: [Date]
        let values: [Double]
        let edges: [Bool]

        init(_ timeline: PressureTimeline) {
            source = timeline.source
            unit = timeline.unit.dimension
            let segments = timeline.segments
            let points = segments.flatMap(\.points)
            times = points.map(\.time)
            values = points.map(\.pressure.value)
            // A segment's first point follows a gap unless it opens the line, and its last point
            // comes before one unless it closes the line.
            edges = segments.indices.flatMap { index in
                segments[index].points.indices.map { position in
                    (position == 0 && index > 0)
                        || (position == segments[index].points.count - 1 && index < segments.count - 1)
                }
            }
        }

        /// The mean of the points that start in `interval`, or `nil` when none does.
        func mean(in interval: DateInterval) -> Measurement<UnitPressure>? {
            let inside = zip(times, values).filter { time, _ in interval.holds(time) }.map(\.1)
            guard !inside.isEmpty else {
                return nil
            }
            return Measurement(value: inside.reduce(0, +) / Double(inside.count), unit: unit)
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
