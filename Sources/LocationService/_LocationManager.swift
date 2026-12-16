import Foundation

// A thin adapter over CLLocationManager, on iOS alone: macOS's Core Location has no when-in-use
// authorization. The decisions (when to ask, which status is an answer, rounding the location)
// live in _LocationService, where the Mac tests reach them; this file only translates Core
// Location's types and callbacks.
#if canImport(CoreLocation) && os(iOS)
import CoreLocation
import os

struct _LocationManager: LocationManager {
    var authorizationStatus: LocationAuthorizationStatus {
        get async {
            // On the main actor, like every manager here (see _AuthorizationRequest).
            await MainActor.run { LocationAuthorizationStatus(CLLocationManager().authorizationStatus) }
        }
    }

    func requestWhenInUseAuthorization() async -> AsyncStream<LocationAuthorizationStatus> {
        await MainActor.run {
            let (statuses, continuation) = AsyncStream.makeStream(of: LocationAuthorizationStatus.self)
            let request = _AuthorizationRequest(continuation)
            // The handler keeps the request, and so its manager, alive until the stream ends.
            continuation.onTermination = { _ in Task { @MainActor in request.end() } }
            request.start()
            return statuses
        }
    }

    func requestLocation() async -> AsyncStream<Result<Coordinate, LocationError>> {
        await MainActor.run {
            let (locations, continuation) = AsyncStream.makeStream(of: Result<Coordinate, LocationError>.self)
            let request = _LocationRequest(continuation)
            continuation.onTermination = { _ in Task { @MainActor in request.end() } }
            request.start()
            return locations
        }
    }

    var lastLocation: Coordinate? {
        get async {
            // Any manager gives the app's last location; on the main actor like every manager here.
            await MainActor.run { CLLocationManager().location.map { Coordinate($0.coordinate) } }
        }
    }
}

// Core Location calls a manager's delegate on the run loop of the thread that made the manager, so
// each request is made, started and ended on the main actor, which has one. Its callbacks then
// arrive on the main thread and only yield to the continuation, which is safe from any thread.
/// One request for when-in-use authorization, reporting each status Core Location gives it.
@MainActor
final class _AuthorizationRequest: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let continuation: AsyncStream<LocationAuthorizationStatus>.Continuation

    /// A request that reports through `continuation`, once started.
    init(_ continuation: AsyncStream<LocationAuthorizationStatus>.Continuation) {
        self.continuation = continuation
    }

    /// Asks the person, if they haven't been asked yet.
    func start() {
        manager.delegate = self
        manager.requestWhenInUseAuthorization()
    }

    /// Stops listening for changes.
    func end() {
        manager.delegate = nil
    }

    // The stream ends with the person's answer, which lets the termination handler go, and with it
    // this request and its manager; an undecided status means they haven't answered yet.
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = LocationAuthorizationStatus(manager.authorizationStatus)
        continuation.yield(status)
        if status != .notDetermined {
            continuation.finish()
        }
    }
}

/// One request for the device's location, at reduced accuracy.
@MainActor
final class _LocationRequest: NSObject, CLLocationManagerDelegate {
    nonisolated private static let logger = Logger(subsystem: "LocationService", category: "_LocationRequest")
    private let manager = CLLocationManager()
    private let continuation: AsyncStream<Result<Coordinate, LocationError>>.Continuation

    /// A request that reports through `continuation`, once started.
    init(_ continuation: AsyncStream<Result<Coordinate, LocationError>>.Continuation) {
        self.continuation = continuation
    }

    /// Asks Core Location for one location, approximate even when the person allowed precise.
    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.requestLocation()
    }

    /// Stops looking.
    func end() {
        manager.stopUpdatingLocation()
        manager.delegate = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // The last is the newest; Core Location never reports an empty list.
        guard let location = locations.last else { return }
        continuation.yield(.success(Coordinate(location.coordinate)))
        continuation.finish()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        continuation.yield(.failure(LocationError(error, logger: Self.logger)))
        continuation.finish()
    }
}

extension LocationAuthorizationStatus {
    /// The status Core Location's `status` means; authorization always, which the app never asks
    /// for but a person may give in Settings, includes while in use.
    init(_ status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .restricted: self = .restricted
        case .denied: self = .denied
        case .authorizedWhenInUse: self = .authorizedWhenInUse
        case .authorizedAlways: self = .authorizedWhenInUse
        // A status a later SDK adds: treated as no access, so the app goes on without a location.
        @unknown default: self = .restricted
        }
    }
}

extension Coordinate {
    /// The point `coordinate` holds.
    fileprivate init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

extension LocationError {
    /// The location error Core Location's `error` means: refused access is `notAuthorized`, and
    /// anything else, a location it couldn't find included, leaves the location `unavailable`.
    fileprivate init(_ error: any Error, logger: Logger) {
        let error = error as NSError
        if error.domain == kCLErrorDomain, error.code == CLError.Code.denied.rawValue {
            self = .notAuthorized
        } else {
            logger.error("Locating failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            self = .unavailable
        }
    }
}
#else
// Where Core Location has no when-in-use authorization (macOS) or doesn't exist (Linux): no
// location for the app, so the service reports the restriction without asking anything.
struct _LocationManager: LocationManager {
    var authorizationStatus: LocationAuthorizationStatus {
        get async { .restricted }
    }

    func requestWhenInUseAuthorization() async -> AsyncStream<LocationAuthorizationStatus> {
        AsyncStream { continuation in
            continuation.yield(.restricted)
            continuation.finish()
        }
    }

    func requestLocation() async -> AsyncStream<Result<Coordinate, LocationError>> {
        AsyncStream { continuation in
            continuation.yield(.failure(.notAuthorized))
            continuation.finish()
        }
    }

    var lastLocation: Coordinate? {
        get async { nil }
    }
}
#endif
