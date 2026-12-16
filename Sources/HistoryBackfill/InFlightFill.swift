import Afluent
import Synchronization

// Afluent's shareFromCache(_:strategy: .cacheUntilCompletionOrCancellation) would do this, but a
// shared unit cancelled before its task starts (a caller already cancelled when it executes, or
// one cancelled the moment it begins) throws from its leading cancellation check before the
// strategy's handleEvents can clear the entry, so the cancelled unit stays in the cache and every
// later fill throws CancellationError at once, for the life of the process (AFLU-105, filed
// upstream). Here every execution of the shared fill, however it ends, clears the slot if the slot
// still holds that fill, so nothing cancelled outlives the executions that saw it. Go back to
// shareFromCache once AFLU-105 is fixed.
// A Mutex rather than an actor: joining is synchronous, at the moment a fill is asked for, so a fill
// asked for while another runs is known to share it. A run asked for but never executed (its caller
// was cancelled first) stays in the slot until the next fill executes it, which is that fill's own
// run in all but its `now`.
/// The fill in flight, which every fill asked for meanwhile joins.
final class InFlightFill: Sendable {
    /// One run of a fill, shared by everyone who joined it.
    struct Run: Sendable {
        /// Which run this is, to tell it from one started after it ended.
        let id: ObjectIdentifier
        /// The run's work; executing it awaits the one shared run, and cancelling an execution
        /// cancels the run.
        let work: AnyAsynchronousUnitOfWork<WeatherFillResult>
    }

    private let current = Mutex<Run?>(nil)

    /// The run in flight, or `start`'s work shared as a new one when none is.
    ///
    /// - Parameter start: The work of a new run, made only when none is in flight.
    /// - Returns: The run to execute.
    func join(orStart start: () -> some AsynchronousUnitOfWork<WeatherFillResult>) -> Run {
        current.withLock { current in
            if let current { return current }
            let shared = start().share()
            let run = Run(id: ObjectIdentifier(shared), work: shared.eraseToAnyUnitOfWork())
            current = run
            return run
        }
    }

    /// Forgets `run` once an execution of it has ended, so the next fill starts a new one; a newer
    /// run is kept.
    ///
    /// - Parameter run: The run whose execution ended.
    func end(_ run: Run) {
        // The run leaves the lock by being returned, so it is released outside it.
        _ = current.withLock { current -> Run? in
            guard current?.id == run.id else { return nil }
            defer { current = nil }
            return current
        }
    }
}
