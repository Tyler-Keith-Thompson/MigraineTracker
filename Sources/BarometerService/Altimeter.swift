import DependencyInjection
import Foundation
import Mockable

/// The device's altimeter, which reports the air pressure its barometer measures: the seam over
/// Core Motion's `CMAltimeter`.
@Mockable
package protocol Altimeter: Sendable {
    /// Whether the device has a barometer to report from.
    var isRelativeAltitudeAvailable: Bool { get }

    /// Whether the person has let the app read motion data.
    var authorizationStatus: MotionAuthorizationStatus { get }

    /// Starts reporting the air pressure, and asks for motion access first if the person hasn't
    /// been asked yet.
    ///
    /// - Parameter handler: Called with each sample, or with the error that ends the updates, on
    ///   any thread, possibly before this returns.
    /// - Returns: The updates just started, to stop them.
    func startRelativeAltitudeUpdates(
        _ handler: @escaping @Sendable (Result<AltimeterSample, BarometerError>) -> Void
    ) -> any AltimeterUpdates
}

/// Updates an ``Altimeter`` has started.
@Mockable
package protocol AltimeterUpdates: Sendable {
    /// Stops the updates. A call to the handler already under way may still finish.
    func stop()
}

extension Container {
    // Named for the barometer, since a later wrapper of CMAltimeter's absolute altitude would
    // otherwise clash with it across the project's modules, which share one package.
    // Unique: every call to startRelativeAltitudeUpdates makes a CMAltimeter of its own, so the
    // conformer holds no state worth sharing.
    /// The altimeter the barometer service reads from.
    package static let barometerAltimeter = Factory { _Altimeter() as Altimeter }
}
