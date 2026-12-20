import BarometerService
import Foundation
import PressureHistory

/// One reading of a series, reduced to what the features need.
struct Sample {
    /// Where the reading came from.
    let source: PressureSource
    /// When it was taken, in seconds since 1970.
    let time: TimeInterval
    /// Its pressure, in hectopascals.
    let hectopascals: Double

    /// A reading of `pressure` taken by `source` at `date`, or `nil` when the pressure or the date is
    /// damaged.
    init?(source: PressureSource, pressure: Measurement<UnitPressure>, date: Date) {
        let hectopascals = pressure.converted(to: .hectopascals).value
        let time = date.timeIntervalSince1970
        guard Self.pressures.contains(hectopascals), Self.dates.contains(time) else {
            return nil
        }
        self.source = source
        self.time = time
        self.hectopascals = hectopascals
    }

    /// The pressures a reading may have and count, in hectopascals: above 0 and below 2000.
    static let pressures: Range<Double> = Double(0).nextUp ..< 2_000
    /// The dates a reading or a migraine start may have and count, in seconds since 1970: from
    /// `Date.distantPast` to `Date.distantFuture`.
    static let dates = Date.distantPast.timeIntervalSince1970 ... Date.distantFuture.timeIntervalSince1970
}

/// One value of a series and when it was taken.
struct TimedValue {
    /// When it was taken, in seconds since 1970.
    let time: TimeInterval
    /// The value, in the series' unit.
    let value: Double
}

extension Sample {
    /// The reading's pressure and when it was taken.
    var timedValue: TimedValue {
        TimedValue(time: time, value: hectopascals)
    }
}

/// One series' value at each whole hour it has one for: the latest taken at the hour or in the
/// tolerance before it, by hours since 1970. Of values taken at the same moment, the lowest counts;
/// the training set has left out the readings others supersede before.
struct HourlyLevels {
    /// The seconds in an hour.
    static let secondsPerHour: TimeInterval = 3_600

    // A dictionary of the hours that have a reading rather than an array over every hour in the
    // range: the range may run far past the readings, and the readings may be years apart.
    private let latest: [Int: TimedValue]

    // The tolerance is under an hour, so each value gives the level of one hour at most: the first
    // whole hour at or after it.
    /// The levels `samples` give, each value counting toward the hour it was taken at or the next
    /// one, when that is no more than `tolerance` after it.
    ///
    /// - Complexity: O(*n*) for *n* samples, in any order.
    init(samples: some Sequence<TimedValue>, tolerance: TimeInterval) {
        latest = samples.reduce(into: [:]) { latest, sample in
            let hour = Int((sample.time / Self.secondsPerHour).rounded(.up))
            guard Self.time(ofHour: hour) - sample.time <= tolerance else {
                return
            }
            if let kept = latest[hour], (kept.time, -kept.value) >= (sample.time, -sample.value) {
                return
            }
            latest[hour] = sample
        }
    }

    /// The hours that have a value, in no set order.
    var hours: Dictionary<Int, TimedValue>.Keys {
        latest.keys
    }

    /// The value at `hour`, or `nil` when the series has none then.
    subscript(hour: Int) -> Double? {
        latest[hour]?.value
    }

    /// When `hour` begins, in seconds since 1970.
    static func time(ofHour hour: Int) -> TimeInterval {
        Double(hour) * secondsPerHour
    }
}

extension PressureHistoryEntry {
    // An hour summed up is all known only once it ends, so it counts then, never before.
    /// The entry as a sample: a reading as it was taken, or an hour's mean at the end of the hour; or
    /// `nil` when its pressure or date is damaged, or it sums up no reading.
    var sample: Sample? {
        switch self {
        case .reading(let reading):
            Sample(source: reading.source, pressure: reading.pressure, date: reading.timestamp)
        case .hourly(let hourly) where hourly.count > 0:
            Sample(source: hourly.source, pressure: hourly.mean, date: hourly.start.addingTimeInterval(HourlyLevels.secondsPerHour))
        case .hourly:
            nil
        }
    }
}
