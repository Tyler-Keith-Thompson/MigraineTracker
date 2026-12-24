public import EventMacros

/// The person picked the unit every pressure shows in.
@Event(name: "pressure_unit_picked")
public struct PressureUnitPicked: Equatable, ExplainedEvent {
    /// The unit picked.
    public var unit: Unit

    // The app's PressureUnit is the screens' and its raw values could change; the event keeps
    // names of its own, which the tracking plan fixes.
    /// A unit of pressure.
    public enum Unit: String, Codable, CaseIterable, Sendable {
        /// Inches of mercury.
        case inchesOfMercury
        /// Hectopascals.
        case hectopascals
    }

    /// The event for a pick of `unit`.
    ///
    /// - Parameter unit: The unit picked.
    public init(unit: Unit) {
        self.unit = unit
    }

    /// What the event means, as Settings' record of what was shared says it.
    public static let explanation = EventExplanation(
        plainName: "Picked the pressure unit",
        properties: [
            "unit": "The unit you picked: inches of mercury or hectopascals."
        ]
    )
}
