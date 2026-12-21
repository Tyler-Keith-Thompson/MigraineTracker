import BarometerService
import LocationService

// The location service's coordinate and the barometer's are the same two numbers, each module
// keeping its own; the weather fill maps one to the other in the same few lines, which cost less
// than either service importing the other.
extension BarometerService::Coordinate {
    /// The point `coordinate` holds.
    init(_ coordinate: LocationService::Coordinate) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}
