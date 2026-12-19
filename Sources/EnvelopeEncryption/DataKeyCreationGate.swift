import DependencyInjection
import Synchronization

// A Mutex rather than an actor: the data key store asks it from synchronous code, inside a store's
// own actor, and one Bool needs no more. Switch to an actor only if opening it ever has to await.
/// Whether this device may make a data key of its own yet.
///
/// Held while the app hasn't learned whether another of the person's devices already shares a key:
/// a key made meanwhile would be a second history beside theirs. Open, a store with no key and
/// nothing sealed makes one, as it always has. An entry the person logs makes one even while it is
/// held (``Purpose/personLogged``).
public final class DataKeyCreationGate: Sendable {
    private let held: Mutex<Bool>

    /// A gate, held or open.
    ///
    /// - Parameter held: Whether ``DataKeyStore/makeDataKey(for:)`` refuses a key for
    ///   ``Purpose/background`` until ``open()`` is called.
    public init(held: Bool = false) {
        self.held = Mutex(held)
    }

    /// Whether making a data key for ``Purpose/background`` waits.
    public var isHeld: Bool {
        held.withLock { $0 }
    }

    /// Lets this device make a data key for any purpose from now on.
    public func open() {
        held.withLock { $0 = false }
    }

    /// Whether a data key may be made for `purpose` now.
    public func admits(_ purpose: Purpose) -> Bool {
        switch purpose {
        case .personLogged: true
        case .background: !isHeld
        }
    }
}

// The person's own entry passes a held gate because the one-tap log must never fail waiting on
// another device. The key it makes is this device's own, which joins the others' keyring the way
// two devices that each made a key offline do: the next pass wraps it for every device, and each
// takes the others'. Rejected: keeping the entry in memory until the gate opens (lost if the app
// is killed first), and opening the gate after a timed wait (the first tap still fails, and a
// background write would make a key on that timer as well).
extension DataKeyCreationGate {
    /// What a data key is made for, which decides whether a held gate refuses it.
    public enum Purpose: Sendable, Hashable {
        /// An entry the person logs themselves, as a migraine from Home, History or their watch:
        /// made at once, held gate or not.
        case personLogged
        /// Anything the app keeps on its own (readings, the weather, the fitted model): refused
        /// while the gate is held.
        case background
    }
}

extension Container {
    // Cached: one gate for as long as the app runs, which the key sharing opens and every store's
    // data key store reads.
    /// Whether this device may make a data key of its own yet: open unless the app registers a held
    /// one, as the iPhone app does until key sharing has looked for another device's key.
    public static let dataKeyCreationGate = Factory(scope: .cached) { DataKeyCreationGate() }
}
