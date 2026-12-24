public import EventMacros

/// The person picked the unit every temperature shows in.
@Event(name: "temperature_unit_picked")
public struct TemperatureUnitPicked: Equatable, ExplainedEvent {
    /// The unit picked.
    public var unit: Unit

    // As PressureUnitPicked's: names of the event's own, which the tracking plan fixes.
    /// A unit of temperature.
    public enum Unit: String, Codable, CaseIterable, Sendable {
        /// Degrees Fahrenheit.
        case fahrenheit
        /// Degrees Celsius.
        case celsius
    }

    /// The event for a pick of `unit`.
    ///
    /// - Parameter unit: The unit picked.
    public init(unit: Unit) {
        self.unit = unit
    }

    /// What the event means, as Settings' record of what was shared says it.
    public static let explanation = EventExplanation(
        plainName: "Picked the temperature unit",
        properties: [
            "unit": "The unit you picked: Fahrenheit or Celsius."
        ]
    )
}
