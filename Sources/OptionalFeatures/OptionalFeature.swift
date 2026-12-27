/// A feature the person can try before it is for everyone, off until they turn it on in Settings,
/// under "Try new features".
///
/// Its raw value is the name its pick is kept under (``OptionalFeaturePreference``), so it never
/// changes while the feature is here. Adding a feature is one case and its words; once it is decided,
/// the case goes, with the path that lost.
///
/// ```swift
/// if preference.turnedOn.contains(.allWeatherChart) { … }
/// ```
public enum OptionalFeature: String, CaseIterable, Hashable, Sendable {
    /// History's chart of the pressure, temperature, humidity and air quality, one above the other
    /// over the same time.
    case allWeatherChart

    /// The feature's name, as its switch says it: "All weather in one chart".
    public var title: String {
        switch self {
        case .allWeatherChart: "All weather in one chart"
        }
    }

    /// What the feature does, in a sentence or two.
    public var summary: String {
        switch self {
        case .allWeatherChart:
            "Shows pressure, temperature, humidity and air quality together, one above the other, in History. "
                + "Your sleep and heart rate variability show under them when you share them in Health."
        }
    }

    /// Where the feature stands, under its switch: "On. History opens on it.", "Off. History shows
    /// one chart at a time."
    ///
    /// - Parameter isOn: Whether the person turned the feature on.
    /// - Returns: The words.
    public func standing(isOn: Bool) -> String {
        switch self {
        case .allWeatherChart: isOn ? "On. History opens on it." : "Off. History shows one chart at a time."
        }
    }
}
