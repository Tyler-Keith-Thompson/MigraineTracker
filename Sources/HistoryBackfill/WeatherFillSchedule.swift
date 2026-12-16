import Afluent
import Clocks
import DependencyInjection
import Foundation
import Mockable
import os

/// When the weather fill runs: while the app is open, at once and then every fifteen minutes, and
/// in the background through background app refresh, about every hour at most.
@Mockable
public protocol WeatherFillSchedule: Sendable {
    /// Has the system run the fill in each background refresh for `identifier`, and asks for the
    /// first.
    ///
    /// Each refresh asks for the next before it fills, no sooner than an hour on, and tells the
    /// system whether the fill succeeded. When its time runs out the fill is cancelled, the history
    /// keeps what it held, and the next refresh asks for the same hours again.
    ///
    /// Call it once, before the app finishes launching, as the system requires.
    ///
    /// - Parameter identifier: An identifier the app's Info.plist lists under
    ///   `BGTaskSchedulerPermittedIdentifiers`.
    func registerBackgroundFill(identifier: String)

    /// Asks the system for a background refresh for `identifier`, no sooner than an hour from now,
    /// in place of any asked for before; for when the app goes to the background.
    ///
    /// - Parameter identifier: The identifier given to ``registerBackgroundFill(identifier:)``.
    func scheduleBackgroundFill(identifier: String)

    /// Fills at once, then again every fifteen minutes, until the task is cancelled; for while the
    /// app is open.
    ///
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

    /// How long the open app waits between fills: the weather source's hourly readings land on the
    /// hour, so a fill each quarter hour shows the new one well within the hour.
    static let activeInterval = Duration.seconds(15 * 60)
    /// How long the open app waits after a fill that knew no location.
    static let noLocationInterval = Duration.seconds(60)
    /// The least time between background refreshes: one weather reading lands each hour.
    static let backgroundInterval = Duration.seconds(60 * 60)

    func registerBackgroundFill(identifier: String) {
        let weatherFill = weatherFill
        let scheduler = scheduler
        let registered = scheduler.register(identifier) { task in
            // The next refresh first, as Apple advises, so one that runs out of time still has one.
            Self.submit(identifier, to: scheduler)
            // Background refresh has no task of ours to run in. The fill's own result says whether
            // it worked, and expiry cancels it, so nothing else needs the handle.
            let fill = Task {
                // The time it runs, which is when the system chose to start it.
                let result = try? await weatherFill.fill(until: Date()).execute()
                task.setTaskCompleted(success: result != nil)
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
    func fillWhileActive() async {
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
            do {
                try await clock.sleep(for: wait)
            } catch {
                return
            }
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

extension Container {
    // Unique: the schedule holds only its fill, scheduler and clock, which their own factories
    // scope.
    /// The schedule the app runs the weather fill on.
    public static let weatherFillSchedule = Factory { _WeatherFillSchedule() as WeatherFillSchedule }
}
