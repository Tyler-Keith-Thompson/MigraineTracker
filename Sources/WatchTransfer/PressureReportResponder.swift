import Afluent
import BarometerService
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import os
import PressureHistory

/// The iPhone's answering of the watch when it asks for the pressure it shows.
@Mockable
public protocol PressureReportResponder: Sendable {
    /// Answers each message the watch sends, until the session's deliveries end: a request with the
    /// newest ``PressureReport``, and anything else, or a request with no report to give, with an empty
    /// answer.
    ///
    /// The answer goes at once when the history holds a weather reading of the current hour, which no
    /// fill asks for again until the hour ends. Otherwise it runs the work `fill` makes first and waits up
    /// to 10 seconds for it; one that takes longer runs on, and what it stores goes to the watch as any
    /// fill's does.
    ///
    /// It asks the system for time in the background from each message until its answer. When that runs
    /// out first, the answer goes without waiting for the fill, and is empty when the report can't be
    /// made within a second.
    ///
    /// It doesn't activate the session; ``WatchInbox/run()`` does. Call it once, as the app launches.
    ///
    /// - Parameter fill: Makes the work that fills the history with the newest weather; called once a
    ///   request that needs it.
    func run(filling fill: @escaping @Sendable () -> any AsynchronousUnitOfWork<Void>) async
}

// The fill is the app's to hand in, as the background refresh takes the work around its fill: the
// module it lives in and this one know nothing of each other, and the watch app builds this one.
struct _PressureReportResponder: PressureReportResponder {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "PressureReportResponder")
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    @ConstructorInjected(Container.pressureReportSender) private var sender: PressureReportSender
    @ConstructorInjected(Container.pressureHistoryStore) private var history: PressureHistoryStore
    @ConstructorInjected(Container.migraineLogClock) private var wallClock: WallClock
    @ConstructorInjected(Container.watchTransferClock) private var clock: AnyClock<Duration>
    @ConstructorInjected(Container.expiringActivity) private var activity: ExpiringActivity

    /// How long an answer waits for its fill, which leaves the watch's 15 seconds room for the rest.
    static let fillLimit = Duration.seconds(10)
    /// How long the report may still take once the system's time has run out, which leaves the answer
    /// the moments before the app is suspended.
    static let expiredLimit = Duration.seconds(1)

    // Each in a task of its own, so one waiting for its fill doesn't hold up the next.
    func run(filling fill: @escaping @Sendable () -> any AsynchronousUnitOfWork<Void>) async {
        await withDiscardingTaskGroup { group in
            for await message in session.receivedMessages {
                group.addTask { await answer(message, filling: fill) }
            }
        }
    }

    // The system's time lasts until its block returns, so the block holds the system's thread, not one of
    // Swift's cooperative pool, until the answer went, as the movement recorder's does. A group rather than
    // its semaphore: the block called as the time runs out waits as well, beside the first, so the system
    // doesn't suspend the app before the answer.
    /// Answers `message`, once.
    private func answer(_ message: WatchMessage, filling fill: @escaping @Sendable () -> any AsynchronousUnitOfWork<Void>) async {
        let answering = DispatchGroup()
        answering.enter()
        defer { answering.leave() }
        let fillWait = SingleValueSubject<Void>()
        let expired = SingleValueSubject<Void>()
        activity.perform(reason: "Answering the watch") { isExpired in
            if isExpired {
                // Refused once each wait has ended.
                try? fillWait.send()
                try? expired.send()
            }
            answering.wait()
        }
        guard PressureReportRequest.isRequest(message.contents) else {
            Self.logger.error("A message from the watch asks for nothing this version knows")
            message.reply([:])
            return
        }
        // It throws nothing but a cancellation, which leaves no report to answer with.
        let report = try? await Race {
            if await !holdsNewestWeather() {
                await run(fill(), until: fillWait)
            }
            return try await sender.newestReport().execute()
        } against: {
            try await expired.execute()
            try await clock.sleep(for: Self.expiredLimit)
            return nil
        }
        message.reply(report?.applicationContext ?? [:])
    }

    // Whenever it was retrieved: the fill counts an hour that has a reading as held until the hour ends, so
    // one started for an older reading would ask for nothing.
    /// Whether the history holds a weather reading of the current hour; `false` when it can't be read.
    private func holdsNewestWeather() async -> Bool {
        let now = wallClock.now
        // The weather source's hours start on the hour of UTC.
        let hour = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
        do {
            return try await history.readings(in: DateInterval(start: hour, end: now)).execute()
                .contains { $0.source == .weather }
        } catch {
            // Payload-free, so it names the failure and carries no reading.
            Self.logger.notice("Reading the history to answer the watch failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    // In a task of its own, which the limit doesn't cancel: every caller of a fill in flight shares it,
    // so cancelling this one would cancel the app's. The limit ends the wait for the subject alone.
    /// Runs `fill` and waits until it ends, `ended` is sent or ``fillLimit`` has passed.
    private func run(_ fill: any AsynchronousUnitOfWork<Void>, until ended: SingleValueSubject<Void>) async {
        Task {
            do {
                try await fill.execute()
            } catch {
                // The fill logs why; an error of unknown shape could carry a value.
                Self.logger.notice("A fill to answer the watch failed: \(String(describing: error), privacy: .private)")
            }
            // Refused once the wait has ended, when no one waits.
            try? ended.send()
        }
        do {
            try await ended.timeout(Self.fillLimit, clock: clock).execute()
        } catch {
            Self.logger.info("The watch is answered before the fill ended")
        }
    }
}

extension Container {
    // Unique: the responder holds nothing of its own; the session and the sender it uses are cached.
    /// The iPhone's answering of the watch when it asks for the pressure it shows.
    public static let pressureReportResponder = Factory { _PressureReportResponder() as PressureReportResponder }
}
