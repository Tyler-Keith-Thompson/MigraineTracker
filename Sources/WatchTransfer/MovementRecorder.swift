import Afluent
import BarometerService
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import os
import WatchMovement

/// The watch's side of its movement: the accelerometer recorded while the app is closed, and each
/// hour of it sent to the iPhone as a few figures.
@Mockable
public protocol MovementRecorder: Sendable {
    /// Records the accelerometer for the next 12 hours, then sends the iPhone each whole hour
    /// recorded that hasn't been sent, oldest first.
    ///
    /// An hour is sent once it ended at least three minutes ago, as the recording runs that late, and
    /// only if it began in the last three days, as it is kept no longer. The first call on a watch
    /// sends nothing: the hours sent start with the one it falls in. An hour nothing was recorded in
    /// is passed over. One whose transfer can't be queued ends the call, and the next one starts
    /// from it.
    ///
    /// Call it each time the app comes to the front. The recording starts at once; the sending runs one
    /// call at a time, in the order made. It asks the system for time to finish once the app leaves the
    /// front, and ends when that runs out or its task is cancelled, once the five minutes of samples
    /// it is reading are read. What was read of an hour by then is kept in memory, and the next call
    /// goes on from there. On a device that can't record, or once the person refused motion access, it
    /// does nothing.
    /// A person not asked yet is asked by the recording's start.
    func run() async
}

// Each hour is read and sent by itself, and the bookmark moved after each, so a pass cut short, as
// the app leaves the front seconds after the person raised their wrist, loses nothing while the
// process lives (MovementHourReader) and at most the hour it was reading once it ends. The bookmark
// moves once WatchConnectivity has the transfer, which it keeps across launches until it arrives; one
// that then fails is sent again as MigraineSender sends any that do. Rejected: a receipt from the
// iPhone, as a migraine has: an hour lost on the way costs one gap in a series that has them whenever
// the watch is on its charger.
struct _MovementRecorder: MovementRecorder {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "MovementRecorder")
    @ConstructorInjected(Container.movementSensor) private var sensor: MovementSensor
    @ConstructorInjected(Container.movementBookmark) private var bookmark: MovementBookmark
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @ConstructorInjected(Container.expiringActivity) private var activity: ExpiringActivity
    // Two passes at once would read and send the same hours twice.
    private let passes = SerialTaskQueue()
    private let reader = MovementHourReader()

    /// The longest Core Motion records from one call, in seconds: 12 hours.
    static let recordingDuration: TimeInterval = 12 * 60 * 60
    /// How far behind the accelerometer its recording may run, in seconds: three minutes.
    static let recordingDelay: TimeInterval = 3 * 60
    /// How long Core Motion keeps what it recorded, in seconds: three days.
    static let recordingRetention: TimeInterval = 3 * 24 * 60 * 60

    // The recording starts before anything waits, so a call cut short while another's pass runs has
    // still extended it: only the reading and the sending are queued.
    //
    // The queue's jobs run in the queue's own task, which no caller's cancellation reaches, so the
    // pass is built as work before it is queued and cancelled from the caller's cancellation
    // handler, as key sharing's is, or once the system's time runs out.
    func run() async {
        guard sensor.isAvailable, sensor.authorizationStatus.allowsRecording else { return }
        sensor.startRecording(for: Self.recordingDuration)
        let pass = MovementPass(reader: reader, bookmark: bookmark, session: session, clock: clock)
        let work = DeferredTask { try await pass.run() }
        let passes = passes
        // The system's time lasts until its block returns, so the block holds the system's thread, not
        // one of Swift's cooperative pool, until the pass ended; one that ended first lets it through.
        let ended = DispatchSemaphore(value: 0)
        defer { ended.signal() }
        activity.perform(reason: "Sending the watch's records to the iPhone") { isExpired in
            if isExpired {
                work.cancel()
            } else {
                ended.wait()
            }
        }
        do {
            try await withTaskCancellationHandler {
                try await passes.enqueue { try await work.execute() }
            } onCancel: {
                work.cancel()
            }
        } catch is CancellationError {
            Self.logger.debug("Sending records to the iPhone was cancelled")
        } catch let error as WatchSessionError {
            // Payload-free, so it names the failure and carries nothing recorded.
            Self.logger.error("Sending records to the iPhone failed: \(String(describing: error), privacy: .public)")
        } catch {
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            Self.logger.error("Sending records to the iPhone failed: \(String(describing: error), privacy: .private)")
        }
    }
}

/// One pass of the recorder: each finished hour read and sent, from the bookmark on.
private struct MovementPass {
    let reader: MovementHourReader
    let bookmark: MovementBookmark
    let session: WatchSession
    let clock: WallClock

    func run() async throws {
        let now = clock.now
        let hourOfNow = MovementHour.start(holding: now)
        // A bookmark past this hour was kept before the clock was set back, and would hold up every
        // hour until the time it names.
        guard let kept = bookmark.hour, kept <= hourOfNow else {
            bookmark.move(to: hourOfNow)
            return
        }
        var hour = max(kept, Self.firstWholeHour(from: now.addingTimeInterval(-_MovementRecorder.recordingRetention)))
        while hour.addingTimeInterval(MovementHour.duration + _MovementRecorder.recordingDelay) <= now {
            // An hour that finished as the pass was cancelled is held by the reader until its transfer is
            // accepted, so the next pass sends it without reading it again.
            if let movement = try await reader.movement(inHourStarting: hour) {
                try await session.transferUserInfo(MovementHourBatch(hours: [movement]).userInfo).execute()
            }
            hour.addTimeInterval(MovementHour.duration)
            bookmark.move(to: hour)
        }
    }

    /// The start of the first whole hour of UTC at or after `date`.
    private static func firstWholeHour(from date: Date) -> Date {
        let start = MovementHour.start(holding: date)
        return start == date ? start : start.addingTimeInterval(MovementHour.duration)
    }
}

extension MotionAuthorizationStatus {
    /// Whether a recording may start: the person allowed it, or is asked by its start.
    fileprivate var allowsRecording: Bool {
        switch self {
        case .authorized, .notDetermined: true
        case .denied, .restricted: false
        }
    }
}

extension Container {
    // Cached: one queue of passes for as long as the app runs.
    /// The watch's side of its movement.
    public static let movementRecorder = Factory(scope: .cached) { _MovementRecorder() as MovementRecorder }
}
