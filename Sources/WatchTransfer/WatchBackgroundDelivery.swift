import Afluent
import DependencyInjection
import Mockable
import os

/// What the watch app does with the time the system gives it in the background to take in what the
/// iPhone sent.
@Mockable
public protocol WatchBackgroundDelivery: Sendable {
    /// Waits until the session has handed over everything waiting, each delivery has been dealt with,
    /// and ``PressureReportKeeper`` has kept the newest report and asked the complications to draw it;
    /// or until the task is cancelled, as the system does when the time runs out.
    ///
    /// The system may suspend the app as soon as it returns. ``MigraineSender/run()``,
    /// ``PressureReportReceiver/run()`` and ``PressureReportKeeper/run()`` do the work, so they run
    /// before it is called.
    func complete() async
}

struct _WatchBackgroundDelivery: WatchBackgroundDelivery {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "WatchBackgroundDelivery")
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    @ConstructorInjected(Container.pressureReportKeeper) private var keeper: PressureReportKeeper

    // In this order: a delivery handed over is dealt with only then, and the report it holds reaches
    // the keeper only after that.
    func complete() async {
        for await isPending in session.contentPending() where !isPending {
            break
        }
        do {
            try await session.deliveriesHandled().execute()
        } catch {
            // Cancelled alone, when the wait below ends at once too.
            Self.logger.debug("The background time ran out before every delivery was dealt with")
        }
        await keeper.waitUntilNewestKept()
    }
}

extension Container {
    // Unique: it holds nothing of its own; the session and the keeper it waits on are cached.
    /// What the watch app does with the time it is given in the background for the iPhone's deliveries.
    public static let watchBackgroundDelivery = Factory { _WatchBackgroundDelivery() as WatchBackgroundDelivery }
}
