import Afluent
import DependencyInjection
import Foundation
import Mockable
import os

/// The watch's side of the pressure it shows: the newest ``PressureReport`` the iPhone sent, for the
/// screen to read as often as it appears.
@Mockable
public protocol PressureReportReceiver: Sendable {
    /// Keeps each report the iPhone sends as the newest, until the session's deliveries end.
    ///
    /// A context that holds no report is dropped, after it is logged, and the newest stays as it
    /// was. It doesn't activate the session; ``MigraineSender/run()`` does, as the app launches.
    ///
    /// Call it once, as the app launches; it returns only when the session's deliveries end.
    func run() async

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
    private let newest = CurrentValueSubject<PressureReport?>(nil)

    func run() async {
        for await context in session.receivedApplicationContext {
            do {
                newest.send(try PressureReport(applicationContext: context))
            } catch {
                // Nothing of what arrived is logged: it may hold a pressure.
                Self.logger.error("Dropped a context from the iPhone that holds no report")
            }
        }
        newest.send(completion: .finished)
    }

    // The subscription is made here, so it holds the newest report from this call on, and read in the
    // reader's own task as it asks for each report, so the reader's cancellation ends the read and
    // there is no task of its own to end.
    func reports() -> AsyncStream<PressureReport> {
        let subscription = newest.makeSubscription()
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

extension Container {
    // Cached: the receiver holds the newest report, which every screen that appears reads.
    /// The watch's side of the pressure it shows.
    public static let pressureReportReceiver = Factory(scope: .cached) { _PressureReportReceiver() as PressureReportReceiver }
}
