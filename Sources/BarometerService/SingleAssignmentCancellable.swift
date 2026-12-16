import Synchronization

// A Mutex rather than an actor: both calls come from synchronous code (AsyncStream's termination
// handler and the sequence's build closure), which can't await an actor's hop. The name and the
// idea come from Rx's SingleAssignmentDisposable.
/// Stops the altimeter's updates exactly once, whether the readings end before or after the
/// updates have started.
///
/// The readings can end while ``Altimeter/startRelativeAltitudeUpdates(_:)`` is still running: its
/// handler runs on another queue and may finish them first. Then there is nothing to stop yet, so
/// ``assign(_:)`` stops the updates as soon as they are handed over.
final class SingleAssignmentCancellable: Sendable {
    private enum State {
        case waiting
        case assigned(any AltimeterUpdates)
        case cancelled
    }

    private let state = Mutex(State.waiting)

    /// Holds `updates` until ``cancel()``, or stops them at once if it already ran.
    func assign(_ updates: any AltimeterUpdates) {
        let cancelledFirst = state.withLock { state in
            guard case .waiting = state else { return true }
            state = .assigned(updates)
            return false
        }
        if cancelledFirst {
            updates.stop()
        }
    }

    /// Stops the assigned updates, once; later calls do nothing.
    func cancel() {
        let updates = state.withLock { state -> (any AltimeterUpdates)? in
            defer { state = .cancelled }
            guard case .assigned(let updates) = state else { return nil }
            return updates
        }
        updates?.stop()
    }
}
