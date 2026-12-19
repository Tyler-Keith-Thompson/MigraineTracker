/// Where this device's data key stands after a pass of key sharing.
public enum KeySharingOutcome: Sendable, Hashable {
    /// The person has no iCloud account the app can use: the device keeps its own key alone, and
    /// may make one.
    case localOnly
    /// The device holds a key and has published itself, and each key it holds is wrapped for each
    /// of the person's devices.
    case shared
    /// Another of the person's devices shares a key this device doesn't hold yet: it has published
    /// itself, makes no key of its own, and waits for that device to wrap one for it.
    case awaitingKey
}
