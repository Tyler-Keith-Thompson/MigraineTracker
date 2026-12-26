import Afluent
import DependencyInjection
import Mockable
import os

/// The watch's complications' side of the pressure report: each report the iPhone sends is kept where
/// the widget extension reads it, and the complications are asked to draw it.
@Mockable
public protocol PressureReportKeeper: Sendable {
    /// Keeps the newest report the receiver holds, then each newer one as it arrives, and asks the
    /// complications for a new timeline after each. It goes on until ``PressureReportReceiver/run()``
    /// ends or the task calling it is cancelled.
    ///
    /// A report that couldn't be kept is logged and dropped, and the complications aren't asked
    /// again: they still show the one kept before. The next report is kept as usual.
    ///
    /// Call it once, as the app launches.
    func run() async

    /// Waits until ``run()`` is done with the newest report the receiver holds: kept, with the
    /// complications asked for a new timeline, or found that it couldn't be kept. It returns at once
    /// when that is so already or no report has arrived, and when the task calling it is cancelled.
    func waitUntilNewestKept() async
}

// Apart from the receiver: the receiver serves the screen, which reads only while it is in front, and
// this serves the complications for as long as the app runs. It reads the receiver's reports rather
// than the session, so the session keeps the one reader the receiver is.
struct _PressureReportKeeper: PressureReportKeeper {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "PressureReportKeeper")
    @ConstructorInjected(Container.pressureReportReceiver) private var receiver: PressureReportReceiver
    @ConstructorInjected(Container.pressureReportStore) private var store: PressureReportStore
    @ConstructorInjected(Container.watchTransferTimelineReloader) private var timelines: TimelineReloader
    /// The last report `run()` was done with, or `nil` before the first.
    private let done = CurrentValueSubject<PressureReport?>(nil)

    func run() async {
        for await report in receiver.reports() {
            defer { done.send(report) }
            do {
                try await store.keep(report).execute()
            } catch is CancellationError {
                return
            } catch {
                // Not retried: the iPhone sends a newer report after its next fill, which replaces this
                // one, and a retry would need a clock and could hold that newer report back.
                // Nothing of the report is logged: it holds a pressure and a migraine risk.
                Self.logger.error("Couldn't keep the newest report for the complications")
                continue
            }
            timelines.reloadAllTimelines()
        }
    }

    // The receiver's newest is read again at each turn: a report that arrives meanwhile takes the
    // place of the one waited for, and the loop above comes to it in its order.
    func waitUntilNewestKept() async {
        do {
            for try await report in done where report == receiver.newestReport {
                return
            }
        } catch {
            // The subject never fails; a cancelled wait ends the loop.
            Self.logger.debug("Waiting for the newest report to be kept ended")
        }
    }
}

extension Container {
    // Cached: the app runs one for as long as it runs, and what waits for it must wait for that one.
    /// What keeps each report the iPhone sends for the watch's complications.
    public static let pressureReportKeeper = Factory(scope: .cached) { _PressureReportKeeper() as PressureReportKeeper }
}
