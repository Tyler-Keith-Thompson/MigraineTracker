import Afluent
import Clocks
import DependencyInjection
import Foundation
import Mockable
import os
import PressureHistory

/// When the weather fill runs: while the app is open, at once and then every fifteen minutes, and
/// in the background through background app refresh, about every hour at most; and the history's
/// compaction after it, once each time the app comes to the front and in each background refresh.
@Mockable
public protocol WeatherFillSchedule: Sendable {
    /// Has the system run the work `beforeFill` makes, the fill, then the work `afterFill` makes,
    /// in each background refresh for `identifier`, and asks for the first.
    ///
    /// Each refresh asks for the next before it fills, no sooner than an hour on, then runs a new
    /// unit of `beforeFill`'s work and waits for it, then fills, then runs a new unit of
    /// `afterFill`'s work and waits for it, then compacts the history
    /// (``/PressureHistory/PressureHistoryStore/compact(now:)``), and only then tells the system
    /// whether the fill succeeded. When its time runs out whichever of these is running is
    /// cancelled and none after it starts, the system is told the refresh failed, the history keeps
    /// what it held, and the next refresh asks for the same hours again. The work before and after
    /// the fill doesn't decide the refresh: a failure of either is logged, the fill runs whatever
    /// the work before it did, and the work after it whatever the fill did.
    ///
    /// Call it once, before the app finishes launching, as the system requires.
    ///
    /// - Parameters:
    ///   - identifier: An identifier the app's Info.plist lists under
    ///     `BGTaskSchedulerPermittedIdentifiers`.
    ///   - beforeFill: Makes the work each refresh does before its fill, such as getting the key
    ///     the history seals what the fill stores under; called once a refresh.
    ///   - afterFill: Makes the work each refresh does with what its fill stored before the system
    ///     may suspend the app, such as notifying the person; called once a refresh.
    func registerBackgroundFill(
        identifier: String,
        beforeFill: @escaping @Sendable () -> any AsynchronousUnitOfWork<Void>,
        afterFill: @escaping @Sendable () -> any AsynchronousUnitOfWork<Void>
    )

    /// Asks the system for a background refresh for `identifier`, no sooner than an hour from now,
    /// in place of any asked for before; for when the app goes to the background.
    ///
    /// - Parameter identifier: The identifier given to ``registerBackgroundFill(identifier:beforeFill:afterFill:)``.
    func scheduleBackgroundFill(identifier: String)

    /// Fills at once, then again every fifteen minutes, until the task is cancelled; for while the
    /// app is open, from its launch on.
    ///
    /// After the first fill, whatever it did, the history is compacted once
    /// (``/PressureHistory/PressureHistoryStore/compact(now:)``); a compaction that fails is logged
    /// and tried again the next time the app comes to the front.
    /// A fill that knew no location is tried again after a minute rather than fifteen, which is
    /// how soon one comes after the person first allows it. A fill that fails is tried again at
    /// the next turn, as is one cancelled by a background refresh it shared, whose time ran out.
    /// Returns once cancelled.
    func fillWhileActive() async
}

struct _WeatherFillSchedule: WeatherFillSchedule {
    private static let logger = Logger(subsystem: "HistoryBackfill", category: "WeatherFillSchedule")
    @ConstructorInjected(Container.weatherFill) private var weatherFill: WeatherFill
    @ConstructorInjected(Container.backgroundTaskScheduler) private var scheduler: BackgroundTaskScheduler
    @ConstructorInjected(Container.historyBackfillClock) private var clock: AnyClock<Duration>
    @ConstructorInjected(Container.pressureHistoryStore) private var historyStore: PressureHistoryStore

    /// How long the open app waits between fills: the weather source's hourly readings land on the
    /// hour, so a fill each quarter hour shows the new one well within the hour.
    static let activeInterval = Duration.seconds(15 * 60)
    /// How long the open app waits after a fill that knew no location.
    static let noLocationInterval = Duration.seconds(60)
    /// The least time between background refreshes: one weather reading lands each hour.
    static let backgroundInterval = Duration.seconds(60 * 60)

    func registerBackgroundFill(
        identifier: String,
        beforeFill: @escaping @Sendable () -> any AsynchronousUnitOfWork<Void>,
        afterFill: @escaping @Sendable () -> any AsynchronousUnitOfWork<Void>
    ) {
        let weatherFill = weatherFill
        let scheduler = scheduler
        let historyStore = historyStore
        let registered = scheduler.register(identifier) { task in
            // The next refresh first, as Apple advises, so one that runs out of time still has one.
            Self.submit(identifier, to: scheduler)
            // Background refresh has no task of ours to run in. The fill's own result says whether
            // it worked, and expiry cancels it, so nothing else needs the handle.
            let fill = Task {
                await Self.run(beforeFill, .beforeFill)
                // The time it runs, which is when the system chose to start it; none once the time
                // ran out during the work before it.
                let result = Task.isCancelled ? nil : try? await weatherFill.fill(until: Date()).execute()
                // Awaited before the system is told the refresh is done, which may suspend the app
                // before the work's notification goes out; ahead of the compaction, which can wait.
                if !Task.isCancelled {
                    await Self.run(afterFill, .afterFill)
                }
                // After the fill, so the weather's hours come first when time is short.
                if !Task.isCancelled {
                    await Self.compact(historyStore)
                }
                // The fill's result, unless the time ran out, during the fill or what came after
                // it: a refresh cut short didn't finish what it was for.
                task.setTaskCompleted(success: result != nil && !Task.isCancelled)
            }
            task.setExpirationHandler { fill.cancel() }
        }
        guard registered else {
            Self.logger.error("Background refresh wasn't registered: is the identifier in BGTaskSchedulerPermittedIdentifiers?")
            return
        }
        Self.submit(identifier, to: scheduler)
    }

    func scheduleBackgroundFill(identifier: String) {
        Self.submit(identifier, to: scheduler)
    }

    // A loop rather than Afluent's TimerSequence: the wait depends on what the last fill did.
    // The compaction comes after the first fill rather than before it, so the screens get the
    // weather's newest hours without waiting on a pass over the whole history.
    func fillWhileActive() async {
        var compacted = false
        while !Task.isCancelled {
            let wait: Duration
            do {
                // The time each fill runs, which it fills up to.
                switch try await weatherFill.fill(until: Date()).execute() {
                case .filled: wait = Self.activeInterval
                case .noLocation: wait = Self.noLocationInterval
                }
            } catch where Task.isCancelled {
                return
            } catch {
                // A CancellationError while this task goes on is a background refresh's, whose time
                // ran out while it shared this fill: a fill that didn't happen, like any other.
                // Payload-free errors name the failure and carry nothing the person recorded.
                Self.logger.notice("A weather fill failed, and is tried again later: \(String(describing: error), privacy: .public)")
                wait = Self.activeInterval
            }
            if !compacted {
                compacted = true
                await Self.compact(historyStore)
                guard !Task.isCancelled else { return }
            }
            do {
                try await clock.sleep(for: wait)
            } catch {
                return
            }
        }
    }

    // The work is the caller's, so its failure is logged and the refresh goes on: the fill is what
    // the refresh is for.
    /// Runs a new unit of the work `make` makes at `stage`, logging a failure.
    private static func run(_ make: @Sendable () -> any AsynchronousUnitOfWork<Void>, _ stage: Stage) async {
        do {
            try await make().execute()
        } catch is CancellationError {
            logger.debug("The work \(stage.rawValue, privacy: .public) a background fill was cancelled")
        } catch {
            // An error of unknown shape could carry a value.
            logger.error("The work \(stage.rawValue, privacy: .public) a background fill failed: \(String(describing: error), privacy: .private)")
        }
    }

    // The time it runs, as for the fill. A failure is logged and left for the next run: the history
    // keeps working uncompacted, and the person can do nothing about it.
    /// Compacts `historyStore` up to now, logging a failure.
    private static func compact(_ historyStore: PressureHistoryStore) async {
        do {
            let change = try await historyStore.compact(now: Date()).execute()
            logger.info("Compacted: \(change.thinnedReadings, privacy: .public) thinned, \(change.summarizedHours, privacy: .public) hours summed up")
        } catch is CancellationError {
            logger.debug("Compacting the history was cancelled")
        } catch {
            // Payload-free errors name the failure and carry nothing the person recorded.
            logger.error("Compacting the history failed: \(String(describing: error), privacy: .public)")
        }
    }

    // A refresh that isn't scheduled isn't a failure the person could act on: background refresh is
    // off, or the system has enough pending. The open app still fills.
    /// Asks `scheduler` for the next background refresh for `identifier`, logging a refusal.
    private static func submit(_ identifier: String, to scheduler: BackgroundTaskScheduler) {
        do {
            try scheduler.submit(identifier, after: backgroundInterval)
        } catch {
            logger.notice("The next background refresh wasn't scheduled")
        }
    }
}

extension _WeatherFillSchedule {
    /// Where the caller's work runs around a background fill, as the log names it.
    fileprivate enum Stage: String {
        case beforeFill = "before"
        case afterFill = "after"
    }
}

extension Container {
    // Unique: the schedule holds only its fill, scheduler, clock and history, which their own
    // factories scope.
    /// The schedule the app runs the weather fill on.
    public static let weatherFillSchedule = Factory { _WeatherFillSchedule() as WeatherFillSchedule }
}
