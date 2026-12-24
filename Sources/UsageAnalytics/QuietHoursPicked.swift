public import EventMacros

// No properties: the hours a person picks say when they sleep, which is theirs, so only that the
// setting was picked is tracked.
/// The person picked the quiet hours no question goes out in.
@Event(name: "quiet_hours_picked")
public struct QuietHoursPicked: Equatable, ExplainedEvent {
    /// The event for a pick of the quiet hours.
    public init() {}

    /// What the event means, as Settings' record of what was shared says it.
    public static let explanation = EventExplanation(plainName: "Picked the quiet hours")
}
