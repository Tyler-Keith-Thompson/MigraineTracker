public import EventMacros

/// The person turned the app's use of their calendar, their Health data or their medications on or
/// off.
@Event(name: "data_use_switched")
public struct DataUseSwitched: Equatable, ExplainedEvent {
    /// What the person let the app use, or stopped it using.
    public var source: Source
    /// Whether they turned it on.
    public var enabled: Bool

    // Names of the event's own, which the tracking plan fixes, as the unit events' are.
    /// Something the person lets the app read for its predictions.
    public enum Source: String, Codable, CaseIterable, Sendable {
        /// Their calendar.
        case calendar
        /// Their Health data.
        case health
        /// Their medications, read from Health.
        case medications
    }

    /// The event for the use of `source` turned on, or off.
    ///
    /// - Parameters:
    ///   - source: What the switch is for.
    ///   - enabled: Whether it was turned on.
    public init(source: Source, enabled: Bool) {
        self.source = source
        self.enabled = enabled
    }

    /// What the event means, as Settings' record of what was shared says it.
    public static let explanation = EventExplanation(
        plainName: "Let Headfront use some of your data, or stopped it",
        properties: [
            "enabled": "Whether you turned it on (true) or off (false).",
            "source": "What the switch is for: your calendar, your Health data or your medications."
        ]
    )
}
