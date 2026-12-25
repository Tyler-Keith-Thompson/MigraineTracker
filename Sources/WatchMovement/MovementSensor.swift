import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable

/// The watch's accelerometer, recorded while the app isn't running: the seam over Core Motion's
/// `CMSensorRecorder`.
@Mockable
package protocol MovementSensor: Sendable {
    /// Whether the device can record its accelerometer.
    var isAvailable: Bool { get }

    /// Whether the person has let the app read motion data.
    var authorizationStatus: MotionAuthorizationStatus { get }

    /// Records the accelerometer for `duration` from now, whether or not the app is running, and
    /// asks for motion access first if the person hasn't been asked yet.
    ///
    /// - Parameter duration: How long to record, in seconds: at most 12 hours.
    func startRecording(for duration: TimeInterval)

    /// `accumulator` with the samples recorded after `start` and up to `end` added, as work that runs
    /// when it is executed.
    ///
    /// A sample at `start` itself isn't one of them, so spans that follow each other give each sample
    /// once.
    ///
    /// - Parameters:
    ///   - start: The start of the span, in the last three days, as a recording is kept no longer.
    ///   - end: Its end, a few minutes later, as the samples are all in memory at once, and at least
    ///     three minutes ago, as the recording runs that late.
    ///   - accumulator: What the samples are added to.
    /// - Returns: Work that yields the accumulator, unchanged when nothing was recorded in the span,
    ///   and never throws but `CancellationError`.
    func movement(from start: Date, to end: Date, addedTo accumulator: MovementAccumulator) -> any AsynchronousUnitOfWork<MovementAccumulator>
}

extension Container {
    // Unique: the conformer holds nothing, and makes a CMSensorRecorder for each call.
    /// The accelerometer the watch's movement is recorded with.
    package static let movementSensor = Factory { _MovementSensor() as MovementSensor }
}
