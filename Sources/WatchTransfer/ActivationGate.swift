import Afluent

// A CurrentValueSubject rather than a SingleValueSubject: activation isn't once. It can fail and then
// succeed (the iPhone activates again after the person switches watches), so the gate must close and
// reopen, where a SingleValueSubject, once sent, stays sent. A subscriber reads the current state as
// it subscribes, so a wait that starts after activation passes at once, and one that starts before
// passes when it ends. Kept apart from the WatchConnectivity conformer, which the Mac can't build, so
// the Mac tests reach it.
/// Whether the watch session is active, which every transfer waits for: closed while the session
/// activates, open once it is active, and failing every wait while its last activation failed, until
/// a later one succeeds.
package struct ActivationGate: Sendable {
    /// Where the session's activation stands.
    package enum State: Sendable, Hashable {
        /// The session is activating, or activating again; a wait waits.
        case activating
        /// The session is active; a wait passes.
        case activated
        /// The session's last activation failed for this reason; a wait throws it.
        case failed(WatchSessionError)
    }

    private let states = CurrentValueSubject(State.activating)

    /// A gate closed until the session activates.
    package init() {}

    /// Moves the gate to `state`: closes it, opens it, or makes waits fail.
    ///
    /// - Parameter state: Where the session's activation now stands.
    package func set(_ state: State) {
        states.send(state)
    }

    /// Work that waits until the session is active.
    ///
    /// - Returns: Work that ends once the gate is open, at once when it already is, and throws the
    ///   ``WatchSessionError`` the last activation failed with, or `CancellationError` when it was
    ///   cancelled while waiting. Cancelling one wait ends no other.
    package func passage() -> some AsynchronousUnitOfWork<Void> {
        let states = states
        return DeferredTask {
            for try await state in states {
                switch state {
                case .activating: continue
                case .activated: return
                case .failed(let error): throw error
                }
            }
            // A subscriber's iteration ends with nil when its task is cancelled; the subject itself
            // never finishes.
            throw CancellationError()
        }
    }
}
