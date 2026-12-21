import Afluent
import DependencyInjection
import Foundation
import Mockable

/// Reads the air pressure where the person is, from the device's barometer.
@Mockable
public protocol BarometerService: Sendable {
    /// The barometer's readings, as they arrive, from the moment an iteration starts.
    ///
    /// Each iteration starts the barometer, asking the person for motion access if they haven't
    /// been asked, and stops it when the iteration ends, is cancelled, or is dropped.
    ///
    /// - Returns: Readings that end by throwing ``BarometerError/unavailable`` where
    ///   ``isAvailable`` says there is none, or ``BarometerError/notAuthorized`` when the person
    ///   refuses motion access, or a restriction forbids it, before or during the readings.
    func readings() -> PressureReadings

    /// Whether the device has a barometer the app records. The simulator and a Mac have none, and an
    /// iPad counts as having none even when its hardware has one, as the history's barometer series
    /// is the iPhone's, synced to the iPad. Where it has none, ``readings()`` end with
    /// ``BarometerError/unavailable`` before their first.
    ///
    /// Asking starts nothing and asks the person nothing.
    var isAvailable: Bool { get }

    /// Whether the person has let the app read motion data, which the barometer needs.
    var authorizationStatus: MotionAuthorizationStatus { get }

    // The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
    // throws is always a BarometerError or, once cancelled, CancellationError.
    /// Asks the person for motion access, which the barometer needs, as work that runs when it is
    /// executed.
    ///
    /// Core Motion has no request of its own: starting the barometer shows its prompt. So the work
    /// starts the barometer, waits for the first reading or the refusal, and stops it. The person
    /// is asked only when they haven't been yet; otherwise the work yields their earlier answer
    /// without starting anything.
    ///
    /// - Returns: Work that yields the authorization once the person has answered, and throws
    ///   ``BarometerError/unavailable`` where ``isAvailable`` says there is no barometer and they
    ///   haven't been asked, or `CancellationError` when it was cancelled before they answered.
    func requestAuthorization() -> any AsynchronousUnitOfWork<MotionAuthorizationStatus>
}

struct _BarometerService: BarometerService {
    @ConstructorInjected(Container.barometerAltimeter) var altimeter: Altimeter
    @ConstructorInjected(Container.barometerDeviceModel) var deviceModel: DeviceModel

    var isAvailable: Bool {
        altimeter.isRelativeAltitudeAvailable && !deviceModel.isIPad
    }

    func readings() -> PressureReadings {
        let altimeter = altimeter
        let deviceModel = deviceModel
        return PressureReadings { continuation in
            // An iteration already cancelled starts nothing, so it never shows the motion prompt.
            guard !Task.isCancelled else {
                continuation.finish()
                return
            }
            // An iPad's barometer would read another place than the iPhone's series it shares, so
            // an iPad starts nothing, as a device with none.
            guard altimeter.isRelativeAltitudeAvailable && !deviceModel.isIPad else {
                continuation.finish(throwing: .unavailable)
                return
            }
            guard altimeter.authorizationStatus.allowsUpdates else {
                continuation.finish(throwing: .notAuthorized)
                return
            }
            let updates = altimeter.startRelativeAltitudeUpdates { update in
                switch update {
                case .success(let sample): continuation.yield(PressureReading(sample))
                case .failure(let error): continuation.finish(throwing: error)
                }
            }
            // The handler runs on the altimeter's queue and can finish the readings before the
            // updates are handed over, so before this handler is set. AsyncStream then runs it when
            // the iteration releases its iterator, the stream's last reference (makeAsyncIterator
            // drops the stream, and this closure runs inside it, so the iterator outlives it); a
            // `for try await` loop releases it as it ends. AnyCancellable stops them once, whichever
            // runs it: the handler, or its release.
            let stop = AnyCancellable { updates.stop() }
            continuation.onTermination { stop.cancel() }
        }
    }
}

extension MotionAuthorizationStatus {
    /// Whether starting updates can give readings: yes once allowed, and while undecided, since
    /// starting them asks the person.
    fileprivate var allowsUpdates: Bool {
        switch self {
        case .notDetermined: true
        case .authorized: true
        case .restricted: false
        case .denied: false
        }
    }
}

extension PressureReading {
    /// The reading the barometer's `sample` holds.
    fileprivate init(_ sample: AltimeterSample) {
        self.init(
            pressure: Measurement(value: sample.pressure, unit: UnitPressure.kilopascals),
            timestamp: sample.timestamp,
            source: .barometer
        )
    }
}

extension Container {
    // Unique: the service holds nothing but its altimeter, and each iteration of its readings
    // starts updates of its own, so there is nothing to share between callers.
    /// The barometer service every screen resolves.
    public static let barometerService = Factory { _BarometerService() as BarometerService }
}
