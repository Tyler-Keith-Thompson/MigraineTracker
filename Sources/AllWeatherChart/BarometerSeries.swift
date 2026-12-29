import Foundation
import PressureTimelineModule
import PressureUnits

/// The barometer's line on the chart of all the weather, there only while it moved differently from the
/// weather for hours (``/PressureTimelineModule/BarometerDepartures``).
///
/// It is drawn on the pressure line's scale and beside it: each point stands as far from the pressure's
/// as the barometer departed from the weather, the constant offset of its height taken out, so any gap
/// between the two lines is a real difference. What it is said to read is what the barometer read.
package struct BarometerSeries {
    /// The line's runs of points, oldest first.
    let segments: [[Point]]
    /// The barometer's newest reading.
    let latest: WeatherSeries.Latest
    /// The newest reading without its unit: "29.12".
    let latestDigits: String
    /// How a reading is written with its unit: "29.12 inHg".
    let written: (Double) -> String
    /// How VoiceOver says a reading, with its unit.
    let spokenValue: (Double) -> String

    /// One point of the line, in the person's unit.
    struct Point: Equatable {
        /// When it is.
        let time: Date
        /// Where it stands on the pressure's scale.
        let value: Double
        /// What the barometer read.
        let reading: Double
    }

    /// The line's points as the plot places them.
    var chartPoints: [[TimelinePoint]] {
        segments.map { $0.map { TimelinePoint(time: $0.time, value: $0.value) } }
    }

    /// The lowest and the highest point on the pressure's scale.
    var extremes: ClosedRange<Double>? {
        let values = segments.flatMap { $0.map(\.value) }
        guard let low = values.min(), let high = values.max() else { return nil }
        return low ... high
    }

    // The line's lowest point isn't its lowest reading once it holds two heights, whose offsets differ.
    /// The lowest and the highest reading, or nil unless they are the line's lowest and highest points as
    /// they are written.
    var readings: ClosedRange<Double>? {
        let points = segments.flatMap(\.self)
        guard let low = points.map(\.reading).min(), let high = points.map(\.reading).max(),
              let lowest = points.min(by: { $0.value < $1.value }), let highest = points.max(by: { $0.value < $1.value }),
              written(low) == written(lowest.reading), written(high) == written(highest.reading) else { return nil }
        return low ... high
    }

    /// What VoiceOver says of the line while no moment is selected: "Latest 29.12 inches of mercury. It
    /// moved differently from the weather."
    var summary: String {
        "Latest \(latest.spoken). It moved differently from the weather."
    }
}

extension PressureCharts {
    /// The barometer's line beside `pressure`, the weather's drawn by `grain`, its numbers written for
    /// `locale`; nil while the barometer follows the weather, or would seem to once averaged.
    func barometerSeries(beside pressure: WeatherSeries, by grain: LineGrain, in locale: Locale) -> BarometerSeries? {
        let unit = barometerTimeline.unit
        guard let last = barometerTimeline.segments.last?.points.last, let newest = pressure.latest?.interval.start else { return nil }
        let segments = segments(beside: pressure.segments.flatMap(\.self), by: grain, upTo: newest)
        guard !segments.isEmpty else { return nil }
        let style = PressureFormatStyle.pressure(in: unit).locale(locale)
        func formatted(_ value: Double) -> FormattedPressure {
            Measurement(value: value, unit: unit.dimension).formatted(style)
        }
        func written(_ value: Double) -> String {
            let pressure = formatted(value)
            return "\(pressure.digits) \(pressure.symbol)"
        }
        let reading = last.pressure.converted(to: unit.dimension).value
        return BarometerSeries(
            segments: segments,
            latest: WeatherSeries.Latest(
                written: written(reading),
                spoken: formatted(reading).spoken,
                interval: DateInterval(start: last.time, duration: barometerTimeline.bucketWidth)
            ),
            latestDigits: formatted(reading).digits,
            written: written,
            spokenValue: { formatted($0).spoken }
        )
    }

    /// The runs of the barometer's points beside `pressure`, the weather's points by `grain`, whose newest
    /// value is at `newest`; none while the departures aren't notable by that grain.
    private func segments(beside pressure: [TimelinePoint], by grain: LineGrain, upTo newest: Date) -> [[BarometerSeries.Point]] {
        guard let length = grain.length else {
            guard barometerDepartures.isNotable else { return [] }
            let values = Dictionary(pressure.map { ($0.time, $0) }) { first, _ in first }
            let points = barometerDepartures.hours.map { hour in
                (hour, values[hour.time].map { point(beside: $0, departure: hour.departure, pressure: hour.pressure) })
            }
            return points.runs { $0.stretch == $1.stretch && $1.time.timeIntervalSince($0.time) == 3_600 }
        }
        let averages = barometerDepartures.averages(over: length, endingAt: newest)
        guard averages.contains(where: \.isNotable) else { return [] }
        // A point of the weather's average stands within the span it is the average of.
        let values = Dictionary(pressure.map { (Int(newest.timeIntervalSince($0.time) / length), $0) }) { first, _ in first }
        let points = averages.map { average in
            (average, values[average.index].map { point(beside: $0, departure: average.departure, pressure: average.pressure) })
        }
        return points.runs { $1.index == $0.index - 1 }
    }

    /// The barometer's point beside `weather`, one of the pressure line's, where it read `pressure` and
    /// departed by `departure`, both in hectopascals.
    private func point(beside weather: TimelinePoint, departure: Double, pressure: Double) -> BarometerSeries.Point {
        func converted(_ hectopascals: Double) -> Double {
            Measurement(value: hectopascals, unit: UnitPressure.hectopascals).converted(to: barometerTimeline.unit.dimension).value
        }
        return BarometerSeries.Point(time: weather.time, value: weather.value + converted(departure), reading: converted(pressure))
    }
}

extension Array {
    /// The points of these in runs, broken where one has none or `joins` doesn't hold of one and the next.
    fileprivate func runs<Source, Point>(joinedWhere joins: (Source, Source) -> Bool) -> [[Point]] where Element == (Source, Point?) {
        var runs: [[Point]] = []
        var previous: Source?
        for (source, point) in self {
            guard let point else { previous = nil; continue }
            if let earlier = previous, joins(earlier, source) {
                runs[runs.count - 1].append(point)
            } else {
                runs.append([point])
            }
            previous = source
        }
        return runs
    }
}
