import Foundation

// Two points are one place within 2 km. Every location kept is rounded to two decimal places of a
// degree (LocationService), cells about 1.1 km north to south and less east to west, so two fixes
// of one spot can fall in neighbouring cells, whose centres stand at most about 1.6 km apart; 2 km
// takes them as one place while a drive to the next town, or up a mountain, leaves it. A barometer
// reads the air at its height, so a change between two places is the climb between them, not the
// weather.
// The haversine formula on a sphere of the Earth's mean radius rather than Core Location's
// `CLLocation.distance(from:)`: an ellipsoid's few metres don't move a 2 km threshold, and the
// module would otherwise link Core Location for one comparison.
extension Coordinate {
    /// How far apart two points may be and count as one place: 2 km.
    public static let samePlaceDistance = Measurement(value: 2, unit: UnitLength.kilometers)

    /// The great-circle distance to `other`, on a sphere of the Earth's mean radius (6371.0088 km).
    ///
    /// - Parameter other: Another point.
    /// - Returns: The distance, in meters; not a number when either point's degrees aren't.
    public func distance(to other: Coordinate) -> Measurement<UnitLength> {
        let radius = 6_371_008.8
        let latitude = latitude * .pi / 180
        let otherLatitude = other.latitude * .pi / 180
        let latitudeChange = otherLatitude - latitude
        let longitudeChange = (other.longitude - longitude) * .pi / 180
        let haversine = sin(latitudeChange / 2) * sin(latitudeChange / 2)
            + cos(latitude) * cos(otherLatitude) * sin(longitudeChange / 2) * sin(longitudeChange / 2)
        let angle = 2 * atan2(haversine.squareRoot(), (1 - haversine).squareRoot())
        return Measurement(value: radius * angle, unit: .meters)
    }

    /// Whether `other` is within ``samePlaceDistance`` of this point.
    ///
    /// - Parameter other: Another point.
    /// - Returns: `true` within 2 km, the distance included; `false` farther, or when either point's
    ///   degrees aren't numbers.
    public func isSamePlace(as other: Coordinate) -> Bool {
        // The values, not the measurements: a distance that isn't a number must answer false, and
        // Measurement's `<=` answers true for one.
        distance(to: other).converted(to: .meters).value <= Self.samePlaceDistance.converted(to: .meters).value
    }

    // A place not known is taken as the same as any other: an unlocated reading (the watch's, the
    // iPhone's before its first fix, anyone's without location access) can't prove a move, and
    // cutting at every unknown would erase most changes for a person without location access or
    // with a watch, whose readings interleave with the located iPhone's. So a move shows only when
    // both ends carry a location; a journey with one end unlocated passes as no move.
    /// Whether two places, either of which may be unknown, may be compared as one: unless both are
    /// known and more than ``samePlaceDistance`` apart.
    ///
    /// - Parameters:
    ///   - first: One place, or `nil` when it isn't known.
    ///   - second: The other place, or `nil` when it isn't known.
    /// - Returns: `true` when either is unknown or the two are within 2 km; `false` when both are
    ///   known and farther apart, or when either known point's degrees aren't numbers.
    public static func areSamePlace(_ first: Coordinate?, _ second: Coordinate?) -> Bool {
        guard let first, let second else { return true }
        return first.isSamePlace(as: second)
    }
}
