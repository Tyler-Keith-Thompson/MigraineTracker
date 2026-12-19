/// Why the data key couldn't be read or made.
public enum DataKeyError: Error, Sendable, Hashable {
    /// No data key is stored, or none with the identifier asked for.
    case missing
    /// A data key is already stored, so no other is made over it.
    case alreadyExists
    /// The stored data key doesn't open with this device's key: the key, its envelope or this
    /// device's key was changed or lost. Or an envelope from another device didn't open.
    case cannotUnwrap
    /// The Keychain can't be read until the device is unlocked for the first time since it
    /// started.
    case locked
    /// This device waits to learn whether another of the person's devices shares a key with it
    /// (``DataKeyCreationGate``), so it makes none of its own yet but for an entry the person logs.
    case awaitingSharedKey
    /// The Keychain, or the key's wrapping, failed in some other way.
    case failure
}
