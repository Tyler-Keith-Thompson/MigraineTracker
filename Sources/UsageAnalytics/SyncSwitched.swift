public import EventMacros

/// The person turned the sync with their other devices on or off.
@Event(name: "sync_switched")
public struct SyncSwitched: Equatable {
    /// Whether they turned it on.
    public var enabled: Bool

    /// The event for the sync turned on, or off.
    ///
    /// - Parameter enabled: Whether it was turned on.
    public init(enabled: Bool) {
        self.enabled = enabled
    }
}
