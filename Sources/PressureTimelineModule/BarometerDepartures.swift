import BarometerService
import Foundation
import PressureHistory

// By the hour, from the history's entries, rather than from the two timelines a chart draws: their
// buckets are as wide as the period asks for, up to days, and a barometer read for ten minutes of a day
// can't be held against the mean of the weather's whole day, which a front moves by more than anything
// looked for here. An hour is the weather's own spacing, so the comparison is the same over every period.
/// How far the barometer stood from the weather's sea-level pressure in each hour both were read, once
/// the constant offset between them, the height of the place, is taken out.
///
/// The barometer's hours are split into stretches of one device family at one place. A stretch also ends
/// at a gap in the readings, unless the hours either side of it are both known to be at one place, as the
/// height may have changed meanwhile. An hour's departure is the barometer's mean less the weather's
/// pressure, less the median of that over the stretch's hours within ``offsetReach`` either side. An hour
/// with fewer than ``fewestHours`` to take the median of has none, nor does one whose weather was read
/// for somewhere more than ``weatherReach`` away.
///
/// The barometer moves differently from the weather (``isNotable``) once ``lastingHours`` hours in a row
/// or more, none more than ``longestPause`` after the one before, depart the same way by their
/// ``Hour/limit`` or more.
///
/// ```swift
/// let departures = BarometerDepartures(entries: week)
/// // departures.isNotable == false: at home the barometer follows the weather
/// ```
public struct BarometerDepartures: Hashable, Sendable {
    /// The hours compared, oldest first.
    public let hours: [Hour]

    /// The departures of the barometer's entries among `entries` from the weather's.
    ///
    /// - Parameter entries: The history's entries from any source, in any order.
    /// - Complexity: O(*n* + *h* log *h*) for *n* entries and *h* hours.
    public init(entries: some Sequence<PressureHistoryEntry>) {
        let entries = Array(entries)
        let weather = WeatherHours(entries)
        let barometer = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals, bucketWidth: Self.hour)
        hours = barometer.stretches.enumerated().flatMap { index, points in
            Self.hours(of: points.compactMap { weather.compared(with: $0) }, stretch: index)
        }
        .sorted { $0.time < $1.time }
    }

    /// Whether the barometer moved differently from the weather for hours.
    public var isNotable: Bool {
        hours.contains(where: \.isLasting)
    }
}

extension BarometerDepartures {
    // Three hectopascals is about 25 metres of height. Under it are the things that part a barometer from
    // an hourly analysis while nothing happens: the analysis's own error (about 1), an hour's step across
    // a front (about 1), two devices' calibrations (up to 1), and a few storeys (0.4 each). The tide is in
    // both. The outlook's 2 hPa is a change in one series; this is a difference of two, with both's errors.
    /// The least departure that counts, in hectopascals, at sea level.
    public static let smallestDeparture = 3.0
    // The offset is no constant up high: it moves by about 0.36 % of itself for each degree the air's
    // temperature does, and by 0.1 % for each hectopascal the weather's pressure does. Ten degrees and
    // fifteen hectopascals from the week's middle are 5 %: 9 hPa in Denver, half of one at 100 metres.
    /// The share of the offset added to ``smallestDeparture``.
    public static let shareOfOffset = 0.05
    // Longer than a front takes to cross between two hourly values, and than a lift or a visit upstairs.
    /// How many hours in a row depart before it counts.
    public static let lastingHours = 3
    // The phone reads its barometer only while the app is open, so hours in a row are rare; past half a
    // working day nothing says the departure went on between two of them.
    /// The longest time from one hour that departs to the next that they count in a row.
    public static let longestPause: TimeInterval = 6 * hour
    // So the hours of a departure that only just lasts, and one stray hour, are fewer than half.
    /// The fewest hours an offset is taken from.
    public static let fewestHours = 8
    // A week's hours: a barometer drifts, and the seasons move the offset, more slowly than that, and a
    // stay of days at another height becomes the new offset rather than a departure for the whole of it.
    /// How far either side of an hour its offset is taken from.
    public static let offsetReach: TimeInterval = 84 * hour
    // After a journey the hours missed are filled in for where the person is then. Within 25 km the
    // sea-level pressure differs by about 1 hPa in a storm, and the weather's own grid is about as coarse.
    /// How far from the barometer the weather may have been read.
    public static let weatherReach = Measurement(value: 25, unit: UnitLength.kilometers)

    static let hour: TimeInterval = 3_600

    /// One hour both the barometer and the weather were read.
    public struct Hour: Hashable, Sendable {
        /// When the hour starts.
        public let time: Date
        /// The mean of what the barometer read in it, in hectopascals.
        public let pressure: Double
        /// How far above the weather's pressure the barometer stood, its offset taken out, in
        /// hectopascals; negative below it.
        public let departure: Double
        /// The departure that counts, either way, in hectopascals: ``smallestDeparture`` and
        /// ``shareOfOffset`` of the offset.
        public let limit: Double
        /// Which stretch of one device at one place the hour is in, counted from the oldest.
        public let stretch: Int
        /// Whether the hour is one of enough in a row that depart by their limits the same way.
        public let isLasting: Bool
    }

    /// The hours in spans of one length counted back from `newest`, averaged: what a line of daily or
    /// weekly averages shows of the barometer.
    ///
    /// - Parameters:
    ///   - length: How long each span is, in seconds.
    ///   - newest: The end of the newest span, the last time it holds.
    /// - Returns: An average for each span holding an hour, oldest first.
    public func averages(over length: TimeInterval, endingAt newest: Date) -> [Average] {
        Dictionary(grouping: hours) { Int(newest.timeIntervalSince($0.time) / length) }
            .sorted { $0.key > $1.key }
            .map { index, hours in
                let departure = hours.map(\.departure).mean
                return Average(
                    index: index,
                    pressure: hours.map(\.pressure).mean,
                    departure: departure,
                    isNotable: hours.contains(where: \.isLasting) && abs(departure) >= hours.map(\.limit).mean
                )
            }
    }

    /// The barometer over one of several spans of time of one length.
    public struct Average: Hashable, Sendable {
        /// How many spans before the newest this one is, 0 for the newest.
        public let index: Int
        /// The mean of the hours' pressures, in hectopascals.
        public let pressure: Double
        /// The mean of the hours' departures, in hectopascals.
        public let departure: Double
        /// Whether the span holds an hour of a lasting departure and departs by the hours' mean limit
        /// as a whole, so it still shows once averaged.
        public let isNotable: Bool
    }
}

extension BarometerDepartures {
    /// An hour's pressure and how far above the weather's it is, the offset still in it.
    fileprivate struct Compared {
        let time: Date
        let pressure: Double
        let difference: Double
    }

    /// The hours of one stretch, oldest first, each with the offset around it taken out.
    fileprivate static func hours(of compared: [Compared], stretch: Int) -> [Hour] {
        var (first, end) = (0, 0)
        let departing = compared.compactMap { hour -> Hour? in
            while compared[first].time < hour.time - offsetReach { first += 1 }
            while end < compared.count, compared[end].time <= hour.time + offsetReach { end += 1 }
            guard end - first >= fewestHours else { return nil }
            let offset = compared[first ..< end].map(\.difference).median
            return Hour(
                time: hour.time,
                pressure: hour.pressure,
                departure: hour.difference - offset,
                limit: smallestDeparture + shareOfOffset * abs(offset),
                stretch: stretch,
                isLasting: false
            )
        }
        return departing
            .runs { $1.goesOnDeparting(from: $0) }
            .flatMap { run in
                let lasts = run.count >= lastingHours && run[0].side != 0
                return lasts ? run.map(\.lasting) : run
            }
    }
}

extension BarometerDepartures.Hour {
    /// 1 when the hour departs by its limit upwards, -1 downwards, 0 when it doesn't.
    fileprivate var side: Int {
        abs(departure) < limit ? 0 : departure > 0 ? 1 : -1
    }

    /// Whether the hour departs the way `earlier`, the one before it, does, and soon enough after it.
    fileprivate func goesOnDeparting(from earlier: Self) -> Bool {
        side == earlier.side && time.timeIntervalSince(earlier.time) <= BarometerDepartures.longestPause
    }

    /// This hour as one of a departure that lasts.
    fileprivate var lasting: Self {
        Self(time: time, pressure: pressure, departure: departure, limit: limit, stretch: stretch, isLasting: true)
    }
}

/// The weather's sea-level pressure at each hour, in hectopascals, and where it was read for.
private struct WeatherHours {
    private let pressures: [Date: Double]
    private let places: [Date: Coordinate]

    init(_ entries: [PressureHistoryEntry]) {
        let line = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals, bucketWidth: BarometerDepartures.hour)
        pressures = line.segments.flatMap(\.points).reduce(into: [:]) { $0[$1.time] = $1.pressure.value }
        places = entries.removingSuperseded().reduce(into: [:]) { places, entry in
            guard case .reading(let reading) = entry, reading.source == .weather else { return }
            places[reading.timestamp] = reading.location
        }
    }

    // The barometer's mean stands for the hour's middle and the weather's value for its start, so the
    // weather's is taken halfway to the next, or a steady fall would read as an offset that turns with it.
    /// The barometer's `point` held against the weather's pressure in the middle of its hour, or at its
    /// start when the next hour's isn't there; `nil` without the hour's weather or when it was read for
    /// somewhere too far away.
    func compared(with point: PressureTimeline.Point) -> BarometerDepartures.Compared? {
        guard let start = pressures[point.time], isNear(point) else { return nil }
        let end = pressures[point.time + BarometerDepartures.hour] ?? start
        return BarometerDepartures.Compared(
            time: point.time, pressure: point.pressure.value, difference: point.pressure.value - (start + end) / 2
        )
    }

    private func isNear(_ point: PressureTimeline.Point) -> Bool {
        guard let place = point.place, let weather = places[point.time] else { return true }
        return place.distance(to: weather) <= BarometerDepartures.weatherReach
    }
}

extension PressureTimeline {
    // By family first, so an iPad's hour between two of the iPhone's doesn't cut the iPhone's stretch.
    /// The line's points in stretches of one device family at one place: a segment and the next are one
    /// stretch only when the points either side of the gap are both known to be at one place.
    fileprivate var stretches: [[Point]] {
        Dictionary(grouping: segments, by: \.deviceFamily).values.flatMap { segments in
            segments.flatMap(\.points).runs { $1.isInStretch(of: $0, width: bucketWidth) }
        }
        .sorted { ($0.first?.time ?? .distantPast) < ($1.first?.time ?? .distantPast) }
    }
}

extension PressureTimeline.Point {
    /// Whether the point follows `earlier` in one stretch.
    fileprivate func isInStretch(of earlier: Self, width: TimeInterval) -> Bool {
        guard time.timeIntervalSince(earlier.time) > width else { return Coordinate.areSamePlace(earlier.place, place) }
        return earlier.place != nil && place != nil && Coordinate.areSamePlace(earlier.place, place)
    }
}

extension Array {
    // What swift-algorithms' `chunked(by:)` gives, which no module here depends on yet: a package for
    // these few lines would cost more than them.
    /// The elements in runs, a new one starting wherever `joins` doesn't hold of an element and the next.
    fileprivate func runs(joinedWhere joins: (Element, Element) -> Bool) -> [[Element]] {
        reduce(into: []) { runs, element in
            if let last = runs.last?.last, joins(last, element) {
                runs[runs.count - 1].append(element)
            } else {
                runs.append([element])
            }
        }
    }
}

extension [Double] {
    /// The mean of these, of which there is one at least.
    fileprivate var mean: Double { reduce(0, +) / Double(count) }

    /// The middle of these in order, or halfway between the middle two; there is one at least.
    fileprivate var median: Double {
        let sorted = sorted()
        return (sorted[(count - 1) / 2] + sorted[count / 2]) / 2
    }
}
