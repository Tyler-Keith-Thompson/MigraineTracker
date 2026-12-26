import Afluent
import DependencyInjection
import Foundation
import Mockable
import os
import Synchronization

/// The watch's side of the pressure it shows: the newest ``PressureReport`` the iPhone sent, for the
/// screen to read as often as it appears.
///
/// A report comes as the session's context, as user info for the watch face, or as the answer to a
/// request, in any order. The newest is the one the iPhone sent last, by its
/// ``PressureReport/sentAt``; one that doesn't say when it was sent, or that comes after one that
/// doesn't, is taken as it arrives.
@Mockable
public protocol PressureReportReceiver: Sendable {
    /// Keeps each report the iPhone sends as the newest, until the session's deliveries end.
    ///
    /// A context that holds no report is dropped, after it is logged, and the newest stays as it
    /// was. It doesn't activate the session; ``MigraineSender/run()`` does, as the app launches.
    ///
    /// Call it once, as the app launches; it returns only when the session's deliveries end.
    func run() async

    /// Takes the report `contents` holds as the newest, unless the iPhone sent it before the one held,
    /// or it is the one held.
    ///
    /// Contents that hold no report are dropped, after it is logged.
    ///
    /// - Parameter contents: What the iPhone sent, as ``PressureReport/applicationContext`` writes it.
    func receive(_ contents: [String: Data])

    /// The newest report, or `nil` before the first arrives.
    var newestReport: PressureReport? { get }

    /// The newest report, then each newer one as it arrives, until the task reading it is cancelled
    /// or ``run()`` ends; nothing until the first arrives.
    ///
    /// - Returns: The reports, newest first and then in the order they arrive.
    func reports() -> AsyncStream<PressureReport>
}

// The newest is held in a subject rather than read from the session's stream by the screen: that
// stream has one reader for as long as the app runs, while the screen reads only while it is in
// front, each time anew, and wants the newest at once. The session hands over the context waiting at
// activation before anything else, so the newest is there as soon as it can be.
struct _PressureReportReceiver: PressureReportReceiver {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "PressureReportReceiver")
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    private let newest = NewestReport()

    func run() async {
        for await context in session.receivedApplicationContext {
            receive(context)
        }
        newest.finish()
    }

    func receive(_ contents: [String: Data]) {
        do {
            newest.take(try PressureReport(applicationContext: contents))
        } catch {
            // Nothing of what arrived is logged: it may hold a pressure.
            Self.logger.error("Dropped what the iPhone sent as a report that holds none")
        }
    }

    var newestReport: PressureReport? { newest.report }

    // The subscription is made here, so it holds the newest report from this call on, and read in the
    // reader's own task as it asks for each report, so the reader's cancellation ends the read and
    // there is no task of its own to end.
    func reports() -> AsyncStream<PressureReport> {
        let subscription = newest.reports.makeSubscription()
        return AsyncStream(unfolding: {
            while let report = try? await subscription.next() {
                if let report {
                    return report
                }
            }
            return nil
        })
    }
}

// A Mutex around the comparison and the send: the context's loop, the migraine sender's and a request's
// answer can bring a report at once, and an older one must not land between the two. Nothing the
// subject does calls back in here. Were the iPhone's clock set back, its reports would be passed over
// until it reads later than the one held, or the watch app launches again; a report held for so rare a
// case beats one that goes back in time each time two arrive out of order.
/// The newest report the iPhone sent, and each one as it becomes that.
private final class NewestReport: Sendable {
    /// The newest report, then each newer one; `nil` until the first.
    let reports = CurrentValueSubject<PressureReport?>(nil)
    private let held = Mutex<PressureReport?>(nil)

    /// The newest report, or `nil` before the first.
    var report: PressureReport? { held.withLock { $0 } }

    /// Takes `report` as the newest, unless the one held was sent later or is the same.
    func take(_ report: PressureReport) {
        held.withLock { held in
            guard report != held else { return }
            if let sent = report.sentAt, let last = held?.sentAt, sent < last { return }
            held = report
            reports.send(report)
        }
    }

    /// Ends ``reports``.
    func finish() {
        reports.send(completion: .finished)
    }
}

extension Container {
    // Cached: the receiver holds the newest report, which every screen that appears reads.
    /// The watch's side of the pressure it shows.
    public static let pressureReportReceiver = Factory(scope: .cached) { _PressureReportReceiver() as PressureReportReceiver }
}
