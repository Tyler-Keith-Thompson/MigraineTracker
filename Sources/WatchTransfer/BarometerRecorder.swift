import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import os
import PressureHistory
import Synchronization

/// The watch's side of the barometer's readings: the first of each minute goes to the iPhone's
/// pressure history, in batches.
@Mockable
public protocol BarometerRecorder: Sendable {
    /// Sends the first of each minute's `readings` to the iPhone, ten to a transfer, and those left
    /// over once `readings` end, until they end.
    ///
    /// A minute an earlier recording already sent a reading of sends none again, so a recording
    /// started in the minute the last one ended sends its first reading from the next minute.
    ///
    /// It goes on until `readings` end even when the task calling it is cancelled, so the readings
    /// of a recording cut short still go: end `readings` to end it. A transfer that fails is sent
    /// again as ``MigraineSender`` sends any that fail; one that keeps failing is lost, as is a batch
    /// still being gathered when the app is closed.
    ///
    /// - Parameter readings: The watch barometer's readings, in the order they were taken.
    func record(_ readings: AsyncStream<PressureReading>) async
}

// The readings wait in memory until a batch is full or the recording ends, and are then
// WatchConnectivity's, which keeps a transfer across launches until it reaches the iPhone. The watch
// keeps no sealed copy of its own, as it does of a migraine: a reading lost on the way costs a minute
// of a series that already has gaps whenever no app is open (charter D6), and the weather's hourly
// series covers them, where a lost migraine is a hole in what the model learns from. A batch rather
// than a transfer a minute: the iPhone takes each in one write and one read of the history.
// Rejected: a batch on a timer as well, which a recording bound to the app being in front (the screen
// ends it as the app leaves the front) has no need of.
//
// The minute of the last reading sent is the recorder's, not a recording's: the screen starts a new
// recording each time the app comes to the front, which can be in the minute the last one sent a
// reading of. It sits behind a Mutex rather than in an actor: each reading takes one quick check
// and nothing is awaited while it's held, so a hop a reading would cost more than the lock. Switch
// to an actor if a check ever needs to await.
final class _BarometerRecorder: BarometerRecorder {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "BarometerRecorder")
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    /// The minute of the last reading sent, across every recording.
    private let minutes = Mutex(OncePerMinute())

    /// How many readings a transfer takes at most: ten minutes of recording.
    static let batchSize = 10

    // Both loops run in tasks of their own, which the caller's cancellation doesn't reach: the
    // caller ends the readings as it is cancelled, and the batch they leave must still be gathered
    // and sent. Awaiting a task's value doesn't cancel it.
    func record(_ readings: AsyncStream<PressureReading>) async {
        let session = session
        let (admitted, admit) = AsyncStream.makeStream(of: PressureReading.self)
        let sending = Task {
            do {
                for try await batch in admitted.batch(strategy: .count(Self.batchSize)) {
                    await Self.send(batch, over: session)
                }
            } catch {
                // The count is a literal above zero, which is the only thing the batches check.
                Self.logger.error("Gathering readings failed: \(String(describing: error), privacy: .public)")
            }
        }
        let thinning = Task {
            for await reading in readings where self.admits(reading) {
                admit.yield(reading)
            }
            admit.finish()
        }
        await thinning.value
        await sending.value
    }

    /// Whether `reading` is the first of its minute, across every recording, which it then
    /// remembers.
    private func admits(_ reading: PressureReading) -> Bool {
        minutes.withLock { $0.admit(reading.timestamp) }
    }

    /// Queues `readings` for the iPhone.
    private static func send(_ readings: [PressureReading], over session: WatchSession) async {
        do {
            try await session.transferUserInfo(PressureReadingBatch(readings: readings).userInfo).execute()
        } catch is CancellationError {
            logger.debug("Sending readings to the iPhone was cancelled")
        } catch let error as WatchSessionError {
            // Payload-free, so it names the failure and carries no reading.
            logger.error("Sending readings to the iPhone failed: \(String(describing: error), privacy: .public)")
        } catch {
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            logger.error("Sending readings to the iPhone failed: \(String(describing: error), privacy: .private)")
        }
    }
}

extension Container {
    // Cached: the recorder holds the minute of the last reading sent, which every recording the
    // screen starts must see, or a recording started in that minute would send it again.
    /// The watch's side of the barometer's readings.
    public static let barometerRecorder = Factory(scope: .cached) { _BarometerRecorder() as BarometerRecorder }
}
