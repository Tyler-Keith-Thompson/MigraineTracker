import DependencyInjection
import Mockable

// The adapter makes its CLLocationManagers on the main actor and the service awaits each one, so
// the status and both requests are async; the requests' streams carry Core Location's delegate
// callbacks.
/// The device's location services: the seam over Core Location's `CLLocationManager`.
@Mockable
package protocol LocationManager: Sendable {
    /// Whether the person has let the app use their location, read on the main actor, where Core
    /// Location's managers are made.
    var authorizationStatus: LocationAuthorizationStatus { get async }

    /// Asks the person to let the app use their location while it is in use, and reports the
    /// authorization until they answer.
    ///
    /// - Returns: The authorization each time Core Location reports it, the current one first,
    ///   ending after the person's answer, or when the iteration is cancelled.
    func requestWhenInUseAuthorization() async -> AsyncStream<LocationAuthorizationStatus>

    /// Asks once for where the device is, at reduced accuracy.
    ///
    /// - Returns: One location, or the error that kept Core Location from finding one, then the
    ///   end; Core Location stops looking when the iteration ends or is cancelled.
    func requestLocation() async -> AsyncStream<Result<Coordinate, LocationError>>

    /// The last location Core Location found for the app, as it gave it, or `nil` when it hasn't
    /// found one; read without starting location services.
    var lastLocation: Coordinate? { get async }
}

extension Container {
    // Unique: every request makes a CLLocationManager of its own, so the conformer holds no state
    // worth sharing.
    /// The location manager the location service asks.
    package static let locationServiceManager = Factory { _LocationManager() as LocationManager }
}
