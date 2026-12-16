import DependencyInjection
import Mockable

// The adapter makes its CLLocationManagers on the main actor and the service awaits each request,
// so both requests are async; their streams carry Core Location's delegate callbacks.
/// The device's location services: the seam over Core Location's `CLLocationManager`.
@Mockable
package protocol LocationManager: Sendable {
    /// Whether the person has let the app use their location.
    var authorizationStatus: LocationAuthorizationStatus { get }

    /// Asks the person to let the app use their location while it is in use, and reports the
    /// authorization as it changes.
    ///
    /// - Returns: The authorization each time Core Location reports it, the current one first,
    ///   until the iteration ends, is cancelled, or is dropped.
    func requestWhenInUseAuthorization() async -> AsyncStream<LocationAuthorizationStatus>

    /// Asks once for where the device is, at reduced accuracy.
    ///
    /// - Returns: One location, or the error that kept Core Location from finding one, then the
    ///   end; Core Location stops looking when the iteration ends, is cancelled, or is dropped.
    func requestLocation() async -> AsyncStream<Result<Coordinate, LocationError>>
}

extension Container {
    // Unique: every request makes a CLLocationManager of its own, so the conformer holds no state
    // worth sharing.
    /// The location manager the location service asks.
    package static let locationManager = Factory { _LocationManager() as LocationManager }
}
