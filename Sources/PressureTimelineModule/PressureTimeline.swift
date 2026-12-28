import BarometerService
import Foundation
import PressureHistory
import PressureUnits

/// One source's pressure over time, as a line chart draws it: the mean pressure in each stretch of
/// time that held a reading, oldest first, broken where a stretch between two held none.
///
/// Only the entries of ``source`` count, and of those no reading another supersedes
/// (``/BarometerService/PressureReading/supersedes(_:)``), such as the weather source's estimate of
/// an hour still in progress once the hour's settled reading is there. The history's entries are split into buckets of
/// ``bucketWidth`` seconds, aligned to the reference date (the first instant of 2001, UTC), and each
/// bucket that holds one becomes a ``Point`` at the bucket's start, at the mean of its pressures in
/// ``unit``. A reading counts once; an hour the history summed up counts as many times as the
/// readings it was worked out from, up to 60, at its mean, so a bucket that holds both weighs each
/// by what it stands for.
///
/// The bucket width is the shortest of 1, 2, 5, 10, 15 and 30 minutes and 1, 2, 3, 6 and 12 hours
/// that keeps the line to at most ``maximumPointCount`` points from the earliest entry's bucket to
/// the latest's, and never shorter than the source's own spacing: an hour for the weather source,
/// which reports hourly, and a minute for the barometer. Past 12 hours a point, the width is the
/// fewest whole days that keep it to that many.
///
/// The points run in ``segments``: a bucket with no entry between two that have one ends a segment,
/// so the line has a gap wherever the history does (the hours the app was closed, for the barometer)
/// rather than a straight stroke across it.
///
/// The barometer's history merges an iPhone's readings with an iPad's
/// (``/BarometerService/DeviceFamily``), and a barometer reads the air at its height, wherever it
/// was. A bucket holding readings of both families is the mean of the iPhone's alone, and a segment
/// holds one family's points at one place: where the family switches from one bucket to the next,
/// or the place does (both known and more than 2 km apart, ``/BarometerService/Coordinate/areSamePlace(_:_:)``), a
/// segment ends, so the line never joins two devices' pressures or the two ends of a journey. Each
/// point's ``Point/place`` is where its earliest counted reading was taken: its own location, or
/// its device's nearest within the hour (``/BarometerService/LocationFixes``).
///
/// An entry whose pressure isn't a finite number above 0 and below 2000 hPa, about twice the
/// sea-level average and more than anywhere a person can be, is damaged and doesn't count.
///
/// ```swift
/// let timeline = PressureTimeline(entries: week, source: .weather, unit: .inchesOfMercury)
/// // timeline.bucketWidth == 3_600: a week of hours is 168 points, within 500
/// ```
public struct PressureTimeline: Hashable, Sendable {
    /// The most points a timeline holds.
    public static let maximumPointCount = 500
    /// The source whose entries the line follows.
    public let source: PressureSource
    /// The unit the points' pressures are in.
    public let unit: PressureUnit
    /// How many seconds of the history each point stands for; the source's own spacing when no
    /// entry counted.
    public let bucketWidth: TimeInterval
    /// The runs of points in adjacent buckets, oldest first, each holding at least one point; none
    /// when no entry counted.
    public let segments: [Segment]
    /// The lowest and the highest point's pressure, in ``unit``, or `nil` when no entry counted.
    public let pressureRange: ClosedRange<Measurement<UnitPressure>>?

    /// The timeline of the `source` entries among `entries`, in `unit`.
    ///
    /// - Parameters:
    ///   - entries: The history's entries from any source, in any order.
    ///   - source: The source whose entries count.
    ///   - unit: The unit the points' pressures are in.
    /// - Complexity: O(*n* + *p* log *p*) for *n* entries and *p* points, at most
    ///   ``maximumPointCount``.
    public init(entries: some Sequence<PressureHistoryEntry>, source: PressureSource, unit: PressureUnit) {
        self.init(entries: entries, source: source, unit: unit, bucketWidth: nil)
    }

    /// The timeline of the `source` entries among `entries`, in `unit`, in buckets of `bucketWidth`
    /// seconds however many points that makes, or, when it is `nil`, of the width that keeps the line
    /// to ``maximumPointCount``.
    ///
    /// - Complexity: O(*n* + *p* log *p*) for *n* entries and *p* points.
    init(entries: some Sequence<PressureHistoryEntry>, source: PressureSource, unit: PressureUnit, bucketWidth fixedWidth: TimeInterval?) {
        let kept = entries.removingSuperseded()
        let samples = zip(kept, kept.map(\.reading).places()).compactMap { entry, place in
            entry.sample(of: source, in: unit, at: place)
        }
        self.source = source
        self.unit = unit
        guard let earliest = samples.map(\.time).min(), let latest = samples.map(\.time).max() else {
            bucketWidth = fixedWidth ?? source.spacing
            segments = []
            pressureRange = nil
            return
        }
        let width = fixedWidth ?? Self.bucketWidth(from: earliest, to: latest, atLeast: source.spacing)
        let totals = samples.reduce(into: [Double: BucketTotal]()) { totals, sample in
            totals[sample.bucket(width: width), default: BucketTotal()].add(sample)
        }
        let points = totals.keys.sorted().map { bucket in
            // Keys come from the totals themselves, so the lookup always finds one, and each holds a
            // sample, so it has a family's total.
            let (family, total) = totals[bucket, default: BucketTotal()].preferred
            return FamilyPoint(
                point: Point(
                    time: Date(timeIntervalSinceReferenceDate: bucket * width),
                    pressure: Measurement(value: total.mean, unit: unit.dimension),
                    place: total.place
                ),
                family: family
            )
        }
        bucketWidth = width
        segments = points
            .runs(width: width) { $0.family == $1.family && Coordinate.areSamePlace($0.point.place, $1.point.place) }
            .map { run in Segment(points: run.map(\.point), deviceFamily: run.first?.family) }
        let pressures = points.map(\.point.pressure)
        // At least one sample counted, so there is at least one point and both ends exist.
        if let lowest = pressures.min(), let highest = pressures.max() {
            pressureRange = lowest ... highest
        } else {
            pressureRange = nil
        }
    }

    // A day and longer come from counting whole days, which finds a day itself when it fits.
    /// The widths a bucket may take below a day, shortest first: 1, 2, 5, 10, 15 and 30 minutes and
    /// 1, 2, 3, 6 and 12 hours, each dividing the next longer whole hour or day evenly.
    static let bucketWidths: [TimeInterval] = [1, 2, 5, 10, 15, 30, 60, 120, 180, 360, 720].map { TimeInterval($0 * 60) }

    /// The shortest bucket width of at least `shortest` that keeps the buckets from `earliest`'s to
    /// `latest`'s to ``maximumPointCount``.
    static func bucketWidth(from earliest: Date, to latest: Date, atLeast shortest: TimeInterval) -> TimeInterval {
        let fits = bucketWidths.first { width in
            width >= shortest && bucketCount(from: earliest, to: latest, width: width) <= maximumPointCount
        }
        if let fits {
            return fits
        }
        // Fewer days than the span over the most points would need more buckets than that, so the
        // count starts there rather than at one, which only saves steps; a day or two more always
        // fits, since a span of one less than the most points, in widths, reaches at most that many
        // buckets on.
        let day = TimeInterval(86_400)
        var days = (latest.timeIntervalSince(earliest) / (day * Double(maximumPointCount))).rounded(.up)
        while bucketCount(from: earliest, to: latest, width: days * day) > maximumPointCount {
            days += 1
        }
        return days * day
    }

    /// How many buckets of `width` seconds there are from the one holding `earliest` to the one
    /// holding `latest`, both included.
    static func bucketCount(from earliest: Date, to latest: Date, width: TimeInterval) -> Int {
        let first = (earliest.timeIntervalSinceReferenceDate / width).rounded(.down)
        let last = (latest.timeIntervalSinceReferenceDate / width).rounded(.down)
        return Int(last - first) + 1
    }
}

extension PressureTimeline {
    /// A point and the family of the device its readings were taken on.
    struct FamilyPoint {
        let point: Point
        let family: DeviceFamily?
    }
}

/// One entry's pressure in a unit, when it was taken, how many readings it stands for, and on
/// which device family.
private struct Sample {
    /// When the reading was taken, or the hour began.
    let time: Date
    /// The pressure, in the timeline's unit.
    let value: Double
    /// How many readings the pressure stands for.
    let weight: Double
    /// The family of the device the barometer that took it is on; `nil` for another source's.
    let family: DeviceFamily?
    /// Where the barometer that took it was; `nil` when that isn't known or for another source's.
    let place: Coordinate?

    /// The index of the bucket of `width` seconds the sample falls in, counted from the reference date.
    func bucket(width: TimeInterval) -> Double {
        (time.timeIntervalSinceReferenceDate / width).rounded(.down)
    }
}

/// The weighted sum of a bucket's pressures, the weight they sum, and the place of the earliest.
private struct Total {
    private var sum: Double = 0
    private var weight: Double = 0
    private var earliest: Date?
    /// Where the earliest sample added was taken, the earlier sample's of two at one time.
    private(set) var place: Coordinate?

    /// The mean of the pressures added, each weighed by what it stands for.
    var mean: Double {
        sum / weight
    }

    mutating func add(_ sample: Sample) {
        sum += sample.value * sample.weight
        weight += sample.weight
        if earliest.map({ sample.time < $0 }) ?? true {
            earliest = sample.time
            place = sample.place
        }
    }
}

// A bucket is one point of the line, and the iPhone's reading of a moment stands over the iPad's,
// as it does a minute at a time in the history: a mean of the two would be a pressure between two
// places, which neither device read.
/// A bucket's totals, one for each device family it holds samples of.
private struct BucketTotal {
    private var totals: [DeviceFamily?: Total] = [:]

    /// The total the bucket's point takes and its family: the iPhone's when it has samples of the
    /// iPhone's, else the iPad's, else those of no family.
    var preferred: (DeviceFamily?, Total) {
        let order: [DeviceFamily?] = [.iPhone, .iPad, nil]
        let family = order.first { totals[$0] != nil } ?? nil
        return (family, totals[family, default: Total()])
    }

    mutating func add(_ sample: Sample) {
        totals[sample.family, default: Total()].add(sample)
    }
}

extension PressureHistoryEntry {
    // An hour summed up stands for its readings, at most one a minute, so up to 60; a count past
    // that is damaged and held to the hour's 60, and one of 0 or below stands for nothing. The histogram counts an
    // hour the same way (HistoryFeature), so the two charts weigh it alike.
    /// The entry's pressure in `unit` with the readings it stands for, taken at `place` for the
    /// barometer's, or `nil` when it is from another source, its pressure is damaged, or it stands
    /// for no reading.
    fileprivate func sample(of source: PressureSource, in unit: PressureUnit, at place: Coordinate?) -> Sample? {
        let (pressure, weight): (Measurement<UnitPressure>, Int) = switch self {
        case .reading(let reading): (reading.pressure, 1)
        case .hourly(let hourly): (hourly.mean, min(hourly.count, 60))
        }
        guard reading.source == source && weight > 0 && PressureTimeline.countedPressures.contains(pressure) else {
            return nil
        }
        return Sample(
            time: timestamp,
            value: pressure.converted(to: unit.dimension).value,
            weight: Double(weight),
            family: deviceFamily,
            place: source == .barometer ? place : nil
        )
    }
}

extension PressureHistoryEntry {
    /// The family of the device the entry's barometer readings were taken on, or `nil` for another
    /// source's.
    fileprivate var deviceFamily: DeviceFamily? {
        switch self {
        case .reading(let reading): reading.deviceFamily
        case .hourly(let hourly): hourly.source == .barometer ? hourly.deviceFamily : nil
        }
    }
}

extension PressureTimeline {
    // The same bounds as the histogram's, written again here rather than shared: the two modules
    // know nothing of each other, and a third for one range would cost more than these two lines.
    /// The pressures an entry may have and count: above 0 and below 2000 hPa.
    static let countedPressures = Measurement(value: 0, unit: UnitPressure.hectopascals).nextUp
        ..< Measurement(value: 2_000, unit: UnitPressure.hectopascals)
}

extension Measurement<UnitPressure> {
    /// The smallest pressure above this one, in the same unit.
    fileprivate var nextUp: Self {
        Measurement(value: value.nextUp, unit: unit)
    }
}

extension PressureSource {
    /// The shortest stretch a point stands for: an hour for the weather source and its forecast,
    /// which report hourly, and a minute for the barometer, which the history keeps at most one reading a minute
    /// of.
    fileprivate var spacing: TimeInterval {
        switch self {
        case .weather, .forecast: TimeInterval(60 * 60)
        case .barometer: TimeInterval(60)
        }
    }
}
