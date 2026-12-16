/// Why the data key couldn't be read or made.
public enum DataKeyError: Error, Sendable, Hashable {
    /// No data key is stored.
    case missing
    /// A data key is already stored, so no other is made over it.
    case alreadyExists
    /// The stored data key doesn't open with this device's key: the key, its envelope or this
    /// device's key was changed or lost.
    case cannotUnwrap
    /// The Keychain can't be read until the device is unlocked for the first time since it
    /// started.
    case locked
    /// The Keychain, or the key's wrapping, failed in some other way.
    case failure
}
