import Afluent
import Clocks
import DependencyInjection

extension AsynchronousUnitOfWork where Success: Sendable {
    // In a task of its own, which neither the limit nor the caller cancels: a weather fill's work is
    // shared with the app's own, which cancelling this would cancel, and a risk worked out late is the last
    // one the service has for the next answer (RiskAnswer). The limit ends the wait alone.
    // WatchTransfer's PressureReportResponder writes the same few lines by hand for its fill. The copy is
    // deliberate: no module the two share is about waiting, and one made for a dozen lines would tie them.
    /// Starts this work, which runs to its end, and waits for its value for at most `limit` on `clock`.
    ///
    /// - Parameters:
    ///   - limit: How long to wait.
    ///   - clock: The clock the limit runs on.
    /// - Returns: The work's value.
    /// - Throws: What the work throws, `TimeoutError` when it takes longer than `limit`, or
    ///   `CancellationError` when the waiting task is cancelled.
    func startAndWait(atMost limit: Duration, clock: AnyClock<Duration>) async throws -> Success {
        let ended = SingleValueSubject<Success>()
        Task {
            // Each send is refused once the wait has ended, when no one waits.
            do {
                let value = try await execute()
                try? ended.send(value)
            } catch {
                try? ended.send(error: error)
            }
        }
        return try await ended.timeout(limit, clock: clock).execute()
    }
}

extension Container {
    // Unique: a continuous clock holds nothing.
    /// The clock Siri's answers limit their waits with.
    static let siriIntentsClock = Factory { AnyClock(ContinuousClock()) }
}
