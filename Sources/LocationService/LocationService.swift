import Afluent
import DependencyInjection
import Foundation
import Mockable

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a LocationError or, once cancelled, CancellationError.
/// Roughly where the person is, from the device's location services, once they allow it.
@Mockable
public protocol LocationService: Sendable {
    /// Whether the person has let the app use their location, read on the main actor, where Core
    /// Location's managers are made.
    var authorizationStatus: LocationAuthorizationStatus { get async }

    /// Asks the person to let the app use their location while it is in use, as work that runs
    /// when it is executed.
    ///
    /// The person is asked only when they haven't been yet; otherwise the work yields their
    /// earlier answer without asking.
    ///
    /// - Returns: Work that yields the authorization once the person has answered, and throws
    ///   `CancellationError` when it was cancelled before they did.
    func requestWhenInUseAuthorization() -> any AsynchronousUnitOfWork<LocationAuthorizationStatus>

    /// Where the device is, roughly, as work that runs when it is executed.
    ///
    /// The location is coarse: Core Location is asked for reduced accuracy, and the latitude and
    /// longitude are rounded to two decimal places of a degree, about a kilometer, so a precise
    /// position never leaves the service. It never asks the person for access.
    ///
    /// - Returns: Work that yields the location, and throws ``LocationError/notAuthorized`` when
    ///   the person hasn't allowed the app to use their location, ``LocationError/unavailable``
    ///   when the device couldn't tell where it is, or `CancellationError` when it was cancelled.
    func currentLocation() -> any AsynchronousUnitOfWork<Coordinate>

    // Core Location keeps the last location it found for the app, which it gives without starting
    // location services: so a background refresh, where an app allowed only while in use can't
    // start them, still knows roughly where the person last was.
    /// Where the device was the last time Core Location found it, roughly, as work that runs when it
    /// is executed.
    ///
    /// The location is coarse as ``currentLocation()``'s is, rounded to two decimal places of a
    /// degree. It never asks the person for access and never starts location services, so it works
    /// in the background.
    ///
    /// - Returns: Work that yields the location, or `nil` when the person hasn't allowed the app to
    ///   use their location or Core Location hasn't found one yet, and throws `CancellationError`
    ///   when it was cancelled.
    func lastKnownLocation() -> any AsynchronousUnitOfWork<Coordinate?>
}

struct _LocationService: LocationService {
    @ConstructorInjected(Container.locationServiceManager) var manager: LocationManager

    var authorizationStatus: LocationAuthorizationStatus {
        get async { await manager.authorizationStatus }
    }

    func requestWhenInUseAuthorization() -> any AsynchronousUnitOfWork<LocationAuthorizationStatus> {
        let manager = manager
        return DeferredTask {
            let current = await manager.authorizationStatus
            // Once the person has answered, asking again shows nothing, so their answer stands.
            guard current == .notDetermined else { return current }
            // A caller that went away while the status was read asks nothing.
            try Task.checkCancellation()
            // Core Location reports the undecided status first, as soon as it is asked, and the
            // answer when the person gives it.
            for await status in await manager.requestWhenInUseAuthorization() where status != .notDetermined {
                return status
            }
            // A cancelled request ends the stream early too, but what it returns then never reaches
            // the caller: Afluent's operation() throws CancellationError after a cancelled body.
            return await manager.authorizationStatus
        }
    }

    func currentLocation() -> any AsynchronousUnitOfWork<Coordinate> {
        let manager = manager
        return DeferredTask {
            guard await manager.authorizationStatus == .authorizedWhenInUse else {
                throw LocationError.notAuthorized
            }
            for await location in await manager.requestLocation() {
                // A failure already buffered when the caller cancelled would otherwise win over
                // the cancellation.
                try Task.checkCancellation()
                return try location.get().coarse
            }
            try Task.checkCancellation()
            throw LocationError.unavailable
        }
    }

    func lastKnownLocation() -> any AsynchronousUnitOfWork<Coordinate?> {
        let manager = manager
        return DeferredTask {
            guard await manager.authorizationStatus == .authorizedWhenInUse else { return nil }
            return await manager.lastLocation?.coarse
        }
    }
}

extension Coordinate {
    // Two decimal places of a degree are 1.1 km of latitude, and less of longitude away from the
    // equator: enough to match the weather where the person is, too coarse to find their home.
    // Rounded here as well as asked of Core Location at reduced accuracy, since a person who
    // allowed precise location can still be given a precise fix.
    /// The point rounded to two decimal places of a degree, halves away from zero.
    fileprivate var coarse: Coordinate {
        Coordinate(latitude: (latitude * 100).rounded() / 100, longitude: (longitude * 100).rounded() / 100)
    }
}

extension Container {
    // Unique: the service holds nothing but its manager, and each request makes a
    // CLLocationManager of its own, so there is nothing to share between callers.
    /// The location service every screen resolves.
    ///
    /// The app may register another service in its place; tests register a `MockLocationService`.
    public static let locationService = Factory { _LocationService() as LocationService }
}
