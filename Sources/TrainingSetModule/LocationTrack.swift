import BarometerService
import Foundation
import PressureHistory

/// Where the person was at each whole hour, and how high the ground was there, read from the
/// history's readings as the pressure is: the latest taken at the hour or in the tolerance before
/// it.
///
/// The location comes from every measured reading that carries one, the barometer's or the weather
/// source's, never a forecast's; the height from the
/// weather source's, which gives it for the place it was asked about. A weather reading that gives
/// no height takes the lowest another weather reading gives at the same location, as the ground's
/// height there doesn't change; one whose height is damaged keeps none. Of readings taken at the
/// same moment, the one furthest south and then west counts, and the lowest height.
struct LocationTrack {
    // Dictionaries of the hours that have a location rather than arrays over every hour, as the
    // pressure's levels are.
    private let locations: [Int: (time: TimeInterval, location: Coordinate)]
    private let elevations: HourlyLevels

    /// The track `entries` give, with `tolerance` before each hour.
    ///
    /// - Complexity: O(*n*) for *n* entries, in any order.
    init(entries: [PressureHistoryEntry], tolerance: TimeInterval) {
        let readings = entries.compactMap(\.placedReading)
        locations = readings.reduce(into: [:]) { latest, reading in
            let hour = Int((reading.time / HourlyLevels.secondsPerHour).rounded(.up))
            guard HourlyLevels.time(ofHour: hour) - reading.time <= tolerance else { return }
            if let kept = latest[hour],
               (kept.time, -kept.location.latitude, -kept.location.longitude)
                >= (reading.time, -reading.location.latitude, -reading.location.longitude) {
                return
            }
            latest[hour] = (reading.time, reading.location)
        }
        // The weather source gives the height of the place asked about, which the history keeps
        // rounded, so readings stored before it gave heights share their place with later ones that
        // do, and take the height from them rather than going without until the next fill.
        let heights = readings.reduce(into: [Coordinate: Double]()) { lowest, reading in
            guard case .given(let height) = reading.elevation else { return }
            lowest[reading.location] = min(lowest[reading.location] ?? height, height)
        }
        elevations = HourlyLevels(
            samples: readings.compactMap { reading in
                reading.elevation.value(borrowingFrom: heights[reading.location]).map { TimedValue(time: reading.time, value: $0) }
            },
            tolerance: tolerance
        )
    }

    /// Where the person was at `hour`, or `nil` when no reading says.
    subscript(hour: Int) -> Coordinate? {
        locations[hour]?.location
    }

    // Two hours: a day's drive moves the sun by less, and a flight across one time zone's border
    // the clock by one alone.
    /// The smallest shift of the solar time that counts as travel, in hours.
    static let shortestTimeZoneShift: Double = 2
    /// The smallest change of the ground's height that counts as travel, in meters.
    static let smallestElevationChange: Double = 500

    /// The shift of the solar time at `hour` from the one of the `hours` before it that differs
    /// most, in hours east, 0 below ``shortestTimeZoneShift``; or `nil` when the track has no
    /// location at `hour` or at any of those before it.
    func timeZoneShift(at hour: Int, overHours hours: Int) -> Double? {
        guard let now = self[hour]?.solarOffset else { return nil }
        let shifts = (hour - hours ..< hour).compactMap { self[$0].map { Self.wrapped(now - $0.solarOffset) } }
        return Self.widest(shifts, threshold: Self.shortestTimeZoneShift)
    }

    /// The change of the ground's height at `hour` from the one of the `hours` before it that differs
    /// most, in meters up, 0 below ``smallestElevationChange``; or `nil` when the track has no height
    /// at `hour` or at any of those before it.
    func elevationChange(at hour: Int, overHours hours: Int) -> Double? {
        guard let now = elevations[hour] else { return nil }
        let changes = (hour - hours ..< hour).compactMap { elevations[$0].map { now - $0 } }
        return Self.widest(changes, threshold: Self.smallestElevationChange)
    }

    // The nearest hour's, of those that differ as much, so the same track always gives the same.
    /// The one of `changes` furthest from 0, the first of those as far; 0 when it is nearer than
    /// `threshold`; `nil` when there are none.
    private static func widest(_ changes: [Double], threshold: Double) -> Double? {
        guard let widest = changes.reversed().max(by: { abs($0) < abs($1) }) else { return nil }
        return abs(widest) < threshold ? 0 : widest
    }

    /// `hours` brought within half a day either way: above -12, up to 12.
    private static func wrapped(_ hours: Double) -> Double {
        let turned = (hours + 12).truncatingRemainder(dividingBy: 24)
        let positive = turned <= 0 ? turned + 24 : turned
        return positive - 12
    }
}

extension Coordinate {
    /// How far the place's mean solar time runs ahead of UTC, in hours: its longitude over 15.
    fileprivate var solarOffset: Double {
        longitude / 15
    }

    /// Whether the point could be on the Earth: a latitude from -90 to 90 and a longitude from -180
    /// to 180.
    fileprivate var isPlausible: Bool {
        (-90 ... 90).contains(latitude) && (-180 ... 180).contains(longitude)
    }
}

/// A reading's place, what it says of the ground's height there, and when it was taken.
private struct PlacedReading {
    /// When it was taken, in seconds since 1970.
    let time: TimeInterval
    /// Where it was taken.
    let location: Coordinate
    /// What the reading says of the ground's height there.
    let elevation: Elevation

    /// What a reading says of the ground's height where it was taken.
    enum Elevation {
        /// A plausible height, in meters, from the weather source.
        case given(Double)
        /// None, from the weather source: the place's height, if another reading there gives it.
        case missing
        /// None to count: the barometer's, which gives the height of the device rather than of the
        /// ground, or a damaged one.
        case ignored

        /// The height to count, `borrowed` standing in for a missing one.
        func value(borrowingFrom borrowed: Double?) -> Double? {
            switch self {
            case .given(let height): height
            case .missing: borrowed
            case .ignored: nil
            }
        }
    }
}

extension PressureHistoryEntry {
    // Readings alone: the hours the history sums up are the barometer's, which carry no height.
    // The Dead Sea's shore, the lowest land, is 430 m below the sea, and Everest's summit 8,849 m
    // above it; a height outside -500 through 9,000 m is damaged and doesn't count.
    // A forecast's location is where the person was when it was asked for, not where they will be
    // at its hour.
    /// The place of a reading that has a plausible location and date, the height only from the
    /// weather source and only when plausible; `nil` for a forecast and any other entry.
    fileprivate var placedReading: PlacedReading? {
        guard case .reading(let reading) = self, reading.source != .forecast, let location = reading.location, location.isPlausible,
              Sample.dates.contains(reading.timestamp.timeIntervalSince1970)
        else {
            return nil
        }
        let meters = reading.elevation?.converted(to: .meters).value
        let elevation: PlacedReading.Elevation
        if reading.source != .weather {
            elevation = .ignored
        } else if let meters, (-500 ... 9_000).contains(meters) {
            elevation = .given(meters)
        } else if meters == nil {
            elevation = .missing
        } else {
            // Damaged rather than missing: the source gave a height, just not one the place can
            // have, so none is borrowed in its place either.
            elevation = .ignored
        }
        return PlacedReading(time: reading.timestamp.timeIntervalSince1970, location: location, elevation: elevation)
    }
}
