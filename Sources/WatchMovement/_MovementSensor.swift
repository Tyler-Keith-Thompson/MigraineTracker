import Afluent
import BarometerService
import Foundation

// A thin adapter over CMSensorRecorder, which only a watch can record with. The decisions (when to
// record, which hours to read and how much at a time, what an hour comes to) live in WatchTransfer's
// MovementRecorder and MovementHourReader and in MovementAccumulator, where the Mac tests reach them;
// this file only translates Core Motion's types.
#if canImport(CoreMotion) && os(watchOS)
import CoreMotion

// A recorder made for each call and let go after it: CMSensorRecorder isn't Sendable, and the
// recording is the system's, which goes on without it.
//
// Reading the samples blocks while Core Motion fetches them, and takes a while for a few minutes', so
// it runs on a queue of its own rather than on a thread of Swift's cooperative pool, of which a watch
// has few. Serial, as Core Motion's list is read from one thread.
struct _MovementSensor: MovementSensor {
    private static let reads = DispatchQueue(label: "WatchMovement.samples", qos: .utility)

    var isAvailable: Bool {
        CMSensorRecorder.isAccelerometerRecordingAvailable()
    }

    var authorizationStatus: MotionAuthorizationStatus {
        MotionAuthorizationStatus(CMSensorRecorder.authorizationStatus())
    }

    func startRecording(for duration: TimeInterval) {
        CMSensorRecorder().recordAccelerometer(forDuration: duration)
    }

    // Core Motion gives the samples after a span's start through its end, as the protocol promises.
    func movement(from start: Date, to end: Date, addedTo accumulator: MovementAccumulator) -> any AsynchronousUnitOfWork<MovementAccumulator> {
        DeferredTask {
            await withCheckedContinuation { continuation in
                Self.reads.async { continuation.resume(returning: Self.adding(from: start, to: end, to: accumulator)) }
            }
        }
    }

    /// `accumulator` with the samples recorded after `start` and up to `end`, read on the calling
    /// thread.
    private static func adding(from start: Date, to end: Date, to accumulator: MovementAccumulator) -> MovementAccumulator {
        var accumulator = accumulator
        // The samples are objects Core Motion makes, 50 a second: they go as the read ends.
        autoreleasepool {
            guard let samples = CMSensorRecorder().accelerometerData(from: start, to: end) else { return }
            for sample in SensorDataSequence(list: samples) {
                let acceleration = sample.acceleration
                accumulator.add(x: acceleration.x, y: acceleration.y, z: acceleration.z, at: sample.startDate)
            }
        }
        return accumulator
    }
}

// CMSensorDataList is only an NSFastEnumeration in Swift, which `for` can't loop over by itself.
/// The samples of a Core Motion list, in order.
private struct SensorDataSequence: Sequence {
    let list: CMSensorDataList

    func makeIterator() -> AnyIterator<CMRecordedAccelerometerData> {
        var elements = NSFastEnumerationIterator(list)
        return AnyIterator { elements.next() as? CMRecordedAccelerometerData }
    }
}

extension MotionAuthorizationStatus {
    // The few lines BarometerService's altimeter has for the same status, whose copy is its file's
    // own: sharing them would put Core Motion's types in that module's interface.
    fileprivate init(_ status: CMAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .restricted: self = .restricted
        case .denied: self = .denied
        case .authorized: self = .authorized
        // A status a later SDK adds: starting the recording lets Core Motion decide.
        @unknown default: self = .notDetermined
        }
    }
}
#else
// Where nothing records the accelerometer in the background (the iPhone, macOS, Linux).
struct _MovementSensor: MovementSensor {
    var isAvailable: Bool { false }

    var authorizationStatus: MotionAuthorizationStatus { .notDetermined }

    func startRecording(for duration: TimeInterval) {}

    func movement(from start: Date, to end: Date, addedTo accumulator: MovementAccumulator) -> any AsynchronousUnitOfWork<MovementAccumulator> {
        DeferredTask { accumulator }
    }
}
#endif
