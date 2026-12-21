import BarometerService
import LocationService

extension PressureReading {
    /// The same reading, taken at `location`, on the same device family.
    func located(at location: BarometerService::Coordinate?) -> PressureReading {
        PressureReading(pressure: pressure, timestamp: timestamp, source: source, location: location, deviceFamily: deviceFamily)
    }
}

// The location service's coordinate and the barometer's are the same two numbers, each module
// keeping its own rather than one service importing the other; the home screen, which uses both, maps
// one to the other.
extension BarometerService::Coordinate {
    /// The point `coordinate` holds.
    init(_ coordinate: LocationService::Coordinate) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}
