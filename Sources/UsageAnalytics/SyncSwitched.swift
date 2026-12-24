public import EventMacros

/// The person turned the sync with their other devices on or off.
@Event(name: "sync_switched")
public struct SyncSwitched: Equatable, ExplainedEvent {
    /// Whether they turned it on.
    public var enabled: Bool

    /// The event for the sync turned on, or off.
    ///
    /// - Parameter enabled: Whether it was turned on.
    public init(enabled: Bool) {
        self.enabled = enabled
    }

    /// What the event means, as Settings' record of what was shared says it.
    public static let explanation = EventExplanation(
        plainName: "Turned sync with your other devices on or off",
        properties: [
            "enabled": "Whether you turned it on (true) or off (false)."
        ]
    )
}
