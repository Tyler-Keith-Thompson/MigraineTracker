// A thin adapter over BGTaskScheduler, where BackgroundTasks has it (iOS); it only translates the
// framework's types.
#if canImport(BackgroundTasks) && os(iOS)
import BackgroundTasks
import Foundation

struct _BackgroundTaskScheduler: BackgroundTaskScheduler {
    func register(_ identifier: String, handler: @escaping @Sendable (any BackgroundRefreshTask) -> Void) -> Bool {
        // No queue: the system calls the handler on a background queue of its own.
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            handler(_BackgroundRefreshTask(task))
        }
    }

    func submit(_ identifier: String, after delay: Duration) throws(BackgroundRefreshError) {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: TimeInterval(delay.components.seconds))
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            throw .notScheduled
        }
    }
}

// BGTask isn't Sendable, but its two calls are safe from any thread, as the framework documents;
// the handler and the work it starts each use it from their own.
/// One task the system started.
struct _BackgroundRefreshTask: BackgroundRefreshTask, @unchecked Sendable {
    private let task: BGTask

    /// The adapter over `task`.
    init(_ task: BGTask) {
        self.task = task
    }

    func setExpirationHandler(_ handler: @escaping @Sendable () -> Void) {
        task.expirationHandler = handler
    }

    func setTaskCompleted(success: Bool) {
        task.setTaskCompleted(success: success)
    }
}
#else
// Where BackgroundTasks has no app refresh (macOS, Linux): nothing registers and nothing is
// scheduled, and the fill runs only while the app is open.
struct _BackgroundTaskScheduler: BackgroundTaskScheduler {
    func register(_ identifier: String, handler: @escaping @Sendable (any BackgroundRefreshTask) -> Void) -> Bool {
        false
    }

    func submit(_ identifier: String, after delay: Duration) throws(BackgroundRefreshError) {
        throw .notScheduled
    }
}
#endif
