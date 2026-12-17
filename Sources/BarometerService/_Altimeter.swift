import Foundation

// A thin adapter over CMAltimeter, which only iOS and watchOS have (the macOS SDK marks it
// unavailable). The decisions (availability, authorization, mapping samples to readings, stopping)
// live in _BarometerService, where the Mac tests reach them; this file only translates Core
// Motion's types.
#if canImport(CoreMotion) && (os(iOS) || os(watchOS))
import CoreMotion
import os

struct _Altimeter: Altimeter {
    private static let logger = Logger(subsystem: "BarometerService", category: "_Altimeter")

    var isRelativeAltitudeAvailable: Bool {
        CMAltimeter.isRelativeAltitudeAvailable()
    }

    var authorizationStatus: MotionAuthorizationStatus {
        MotionAuthorizationStatus(CMAltimeter.authorizationStatus())
    }

    func startRelativeAltitudeUpdates(
        _ handler: @escaping @Sendable (Result<AltimeterSample, BarometerError>) -> Void
    ) -> any AltimeterUpdates {
        _AltimeterUpdates { altimeter, queue in
            altimeter.startRelativeAltitudeUpdates(to: queue) { data, error in
                if let data {
                    handler(.success(AltimeterSample(data)))
                } else if let error {
                    handler(.failure(BarometerError(error, logger: Self.logger)))
                }
            }
        }
    }
}

/// One CMAltimeter's updates, started and stopped on its own serial queue.
struct _AltimeterUpdates: AltimeterUpdates {
    // CMAltimeter isn't Sendable. Every call on it, start and stop alike, runs as an operation on
    // `queue`, which runs one at a time, so no two threads touch it at once. An OperationQueue
    // orders its operations by readiness and priority, not by when they were added, so stopping
    // depends on starting: a stop asked for at once still runs after the start.
    nonisolated(unsafe) let altimeter = CMAltimeter()
    let queue: OperationQueue
    let started: Operation

    /// Updates that `start` begins, as the first operation on the altimeter's queue.
    init(_ start: @escaping @Sendable (CMAltimeter, OperationQueue) -> Void) {
        let queue = OperationQueue()
        queue.name = "BarometerService.Altimeter"
        queue.maxConcurrentOperationCount = 1
        self.queue = queue
        nonisolated(unsafe) let altimeter = altimeter
        started = BlockOperation { start(altimeter, queue) }
        queue.addOperation(started)
    }

    func stop() {
        nonisolated(unsafe) let altimeter = altimeter
        let stopped = BlockOperation { altimeter.stopRelativeAltitudeUpdates() }
        stopped.addDependency(started)
        queue.addOperation(stopped)
    }
}

extension MotionAuthorizationStatus {
    fileprivate init(_ status: CMAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .restricted: self = .restricted
        case .denied: self = .denied
        case .authorized: self = .authorized
        // A status a later SDK adds: starting the updates lets Core Motion decide, and its error,
        // if any, ends the readings.
        @unknown default: self = .notDetermined
        }
    }
}

extension AltimeterSample {
    /// The sample `data` holds, its timestamp moved from seconds since the device booted to a date.
    fileprivate init(_ data: CMAltitudeData) {
        let age = ProcessInfo.processInfo.systemUptime - data.timestamp
        self.init(pressure: data.pressure.doubleValue, timestamp: Date(timeIntervalSinceNow: -age))
    }
}

extension BarometerError {
    /// The barometer error Core Motion's `error` means: refused motion access is `notAuthorized`,
    /// and anything else leaves the barometer `unavailable`.
    fileprivate init(_ error: any Error, logger: Logger) {
        let error = error as NSError
        let notAuthorized = [CMErrorMotionActivityNotAuthorized, CMErrorNotAuthorized].map { Int($0.rawValue) }
        if error.domain == CMErrorDomain, notAuthorized.contains(error.code) {
            self = .notAuthorized
        } else {
            logger.error("Altimeter updates failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            self = .unavailable
        }
    }
}
#else
// Where Core Motion has no altimeter (macOS, Linux): no barometer, so the service reports
// `unavailable` without starting anything.
struct _Altimeter: Altimeter {
    var isRelativeAltitudeAvailable: Bool { false }

    var authorizationStatus: MotionAuthorizationStatus { .notDetermined }

    func startRelativeAltitudeUpdates(
        _ handler: @escaping @Sendable (Result<AltimeterSample, BarometerError>) -> Void
    ) -> any AltimeterUpdates {
        handler(.failure(.unavailable))
        return _AltimeterUpdates()
    }
}

/// Updates that never started, so stopping them does nothing.
struct _AltimeterUpdates: AltimeterUpdates {
    func stop() {}
}
#endif
