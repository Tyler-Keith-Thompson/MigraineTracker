// BarometerService has a Coordinate of its own, on PressureReading. Each service keeps its own
// rather than one importing the other, and the feature that records readings maps one to the
// other: a struct of two doubles duplicated costs less than coupling two services. Both can go to
// the shared model module PressureReading moves to (MT-26).
/// A point on the Earth, as latitude and longitude in degrees (WGS 84, as Core Location reports).
public struct Coordinate: Sendable, Hashable, Codable {
    /// Degrees north of the equator, negative to the south.
    public let latitude: Double
    /// Degrees east of the prime meridian, negative to the west.
    public let longitude: Double

    /// The point at `latitude` and `longitude`.
    ///
    /// - Parameters:
    ///   - latitude: Degrees north of the equator, negative to the south.
    ///   - longitude: Degrees east of the prime meridian, negative to the west.
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}
