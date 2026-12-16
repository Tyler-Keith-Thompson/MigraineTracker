import DependencyInjection
import Mockable

// A seam over BGTaskScheduler, which only an app on a device or in the simulator can use: the
// decisions (what a refresh runs, when the next is asked for, what expiry ends) live in
// _WeatherFillSchedule, where the Mac tests reach them through a mock of this.
/// The system's scheduler of background work: the seam over BackgroundTasks' `BGTaskScheduler`.
@Mockable
package protocol BackgroundTaskScheduler: Sendable {
    /// Has the system call `handler` with each background refresh task it starts for `identifier`.
    ///
    /// - Parameters:
    ///   - identifier: One of the identifiers the app's Info.plist permits.
    ///   - handler: Called with each task, on a queue of the system's.
    /// - Returns: Whether the system took the registration; it refuses an identifier the app's
    ///   Info.plist doesn't permit, and every registration after the app has finished launching.
    func register(_ identifier: String, handler: @escaping @Sendable (any BackgroundRefreshTask) -> Void) -> Bool

    /// Asks the system for a background refresh for `identifier`, no sooner than `delay` from now,
    /// in place of any asked for before.
    ///
    /// - Parameters:
    ///   - identifier: An identifier registered with ``register(_:handler:)``.
    ///   - delay: The least time before the refresh; the system picks when, often much later.
    /// - Throws: ``BackgroundRefreshError/notScheduled`` when the system refused.
    func submit(_ identifier: String, after delay: Duration) throws(BackgroundRefreshError)
}

/// One background refresh the system started: the seam over BackgroundTasks' `BGAppRefreshTask`.
@Mockable
package protocol BackgroundRefreshTask: Sendable {
    /// Has the system call `handler` when the task's time runs out.
    func setExpirationHandler(_ handler: @escaping @Sendable () -> Void)

    /// Tells the system the task is done, and whether it did what it was for.
    func setTaskCompleted(success: Bool)
}

/// Why the system wouldn't schedule a background refresh.
package enum BackgroundRefreshError: Error, Sendable, Hashable {
    /// The system refused it: background refresh is off for the app or on the device, too many are
    /// pending, or the identifier isn't permitted.
    case notScheduled
}

extension Container {
    // Unique: the adapter holds nothing; BGTaskScheduler.shared holds the state.
    /// The scheduler the weather fill's background refresh goes through.
    package static let backgroundTaskScheduler = Factory { _BackgroundTaskScheduler() as BackgroundTaskScheduler }
}
