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
    /// The family of the device the barometer that took it is on, or `nil` for another source's.
    let deviceFamily: DeviceFamily?
    /// Where the barometer that took it was, or `nil` when that isn't known or it is another
    /// source's.
    let place: Coordinate?

    /// A reading of `pressure` taken by `source` at `date`, on a device of `deviceFamily` at `place`
    /// for the barometer's (both passed over for another source's), or `nil` when the pressure or
    /// the date is damaged.
    init?(
        source: PressureSource,
        pressure: Measurement<UnitPressure>,
        date: Date,
        deviceFamily: DeviceFamily? = nil,
        place: Coordinate? = nil
    ) {
        let hectopascals = pressure.converted(to: .hectopascals).value
        let time = date.timeIntervalSince1970
        guard Self.pressures.contains(hectopascals), Self.dates.contains(time) else {
            return nil
        }
        self.source = source
        self.time = time
        self.hectopascals = hectopascals
        // A summary of another source's, which no version writes, carries a family it never had.
        self.deviceFamily = source == .barometer ? deviceFamily : nil
        self.place = source == .barometer ? place : nil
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
    /// The family of the device whose barometer took it, or `nil` for any other series' value.
    var deviceFamily: DeviceFamily?
    /// Where the barometer that took it was, or `nil` when that isn't known or for any other
    /// series' value.
    var place: Coordinate?
}

extension Sample {
    /// The reading's pressure, when it was taken, and on which device family where.
    var timedValue: TimedValue {
        TimedValue(time: time, value: hectopascals, deviceFamily: deviceFamily, place: place)
    }
}

// An iPhone's value over an iPad's in an hour's window, whenever in it each was taken: the hour's
// level is one data point, and the iPhone's stands over the iPad's, as it does a minute at a time
// in the history. So an hour both recorded is the iPhone's, and its changes reach the iPhone's hours
// around it.
/// One series' value at each whole hour it has one for: the latest taken at the hour or in the
/// tolerance before it, by hours since 1970, an iPhone's barometer value over an iPad's whenever
/// taken. Of values taken at the same moment, the lowest counts; the training set has left out the
/// readings others supersede before.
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
            if let kept = latest[hour], (kept.standing, kept.time, -kept.value) >= (sample.standing, sample.time, -sample.value) {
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

    // A change between two places is no change in the weather: a barometer reads the air at its
    // height, so the iPhone carried up a mountain, or an iPad left at home beside an iPhone carried
    // elsewhere, reads the climb between the places as a fall. Two devices in one place differ too,
    // by their floors and their sensors, so a change is worked out only between values of one
    // family taken at one place (Coordinate.areSamePlace: within 2 km, or either unknown, as an unlocated reading can't prove a move). The
    // weather's series is never cut this way: its sea-level pressure is already corrected for
    // height, at the place each fill asked for, and a change across a journey is weather the
    // person met.
    /// The value at `hour` less the value `hours` hours before it, or `nil` when either is missing,
    /// or the two were taken on devices of different families or at places both known and more than
    /// 2 km apart.
    func change(at hour: Int, since hours: Int) -> Double? {
        guard let now = latest[hour],
              let then = latest[hour - hours],
              now.deviceFamily == then.deviceFamily,
              Coordinate.areSamePlace(now.place, then.place) else {
            return nil
        }
        return now.value - then.value
    }

    /// When `hour` begins, in seconds since 1970.
    static func time(ofHour hour: Int) -> TimeInterval {
        Double(hour) * secondsPerHour
    }
}

extension TimedValue {
    /// Where the value ranks in an hour's window before its time: an iPad's below every other.
    fileprivate var standing: Int {
        deviceFamily == .iPad ? 0 : 1
    }
}

extension PressureHistoryEntry {
    // An hour summed up is all known only once it ends, so it counts then, never before.
    /// The entry as a sample taken at `place`: a reading as it was taken, or an hour's mean at the
    /// end of the hour; or `nil` when its pressure or date is damaged, or it sums up no reading.
    func sample(at place: Coordinate?) -> Sample? {
        switch self {
        case .reading(let reading):
            Sample(source: reading.source, pressure: reading.pressure, date: reading.timestamp, deviceFamily: reading.deviceFamily, place: place)
        case .hourly(let hourly) where hourly.count > 0:
            Sample(
                source: hourly.source,
                pressure: hourly.mean,
                date: hourly.start.addingTimeInterval(HourlyLevels.secondsPerHour),
                deviceFamily: hourly.deviceFamily,
                place: place
            )
        case .hourly:
            nil
        }
    }
}
