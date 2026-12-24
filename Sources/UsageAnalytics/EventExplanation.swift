public import Events

/// What an event means in plain words: the name a person reads for it, and one line for each of its
/// properties.
///
/// Settings shows these beside each event in the record of what Headfront shared, so every event the
/// app tracks carries one: the app's own as ``ExplainedEvent``, Traffluent's in this module's table,
/// and the tracking plan's tests fail for an event or property without its words.
public struct EventExplanation: Sendable, Equatable {
    /// What the person did, as they would say it ("Picked the pressure unit").
    public let plainName: String
    /// What each property means, in one sentence, by the property's name.
    public let properties: [String: String]

    /// The explanation of an event the person reads as `plainName`, whose properties mean
    /// `properties`.
    ///
    /// - Parameters:
    ///   - plainName: What the person did, as they would say it.
    ///   - properties: What each property means, by its name; none by default.
    public init(plainName: String, properties: [String: String] = [:]) {
        self.plainName = plainName
        self.properties = properties
    }
}

/// An event that says what it means in plain words.
public protocol ExplainedEvent: Event {
    /// What the event and each of its properties mean.
    static var explanation: EventExplanation { get }
}

extension EventExplanation {
    /// The explanation of the event whose name is `name`: one of the app's own, found among every
    /// event the app links, or one of Traffluent's that the app tracks.
    ///
    /// - Parameter name: The event's name (`Event.name`).
    /// - Returns: Its explanation, or nil for an event the app doesn't explain.
    public static func ofEvent(named name: String) -> EventExplanation? {
        appEvents[name] ?? libraryEvents[name]
    }

    // Read once, from the events the app links, so a new event needs no line here: its own file says
    // what it means.
    /// The app's own events' explanations, by name.
    private static let appEvents: [String: EventExplanation] = Dictionary(
        DiscoveredEvent.all.compactMap { event in
            (event.type as? any ExplainedEvent.Type).map { (event.schema.name, $0.explanation) }
        }
    ) { first, _ in first }

    // Named by their names rather than their types: ScreenViewed's would bring SwiftUI into this
    // module, as PostHogBatchEncoder says. These are the library's events the app tracks: the screen
    // views its views track and the sessions its tracker's enricher adds.
    /// The explanations of Traffluent's events the app tracks, by name.
    static let libraryEvents: [String: EventExplanation] = [
        "ScreenViewed": EventExplanation(
            plainName: "Opened a screen",
            properties: ["screen": "Which screen you opened: Home, History, Insights, Settings or the introduction."]
        ),
        "SessionStarted": EventExplanation(plainName: "Started using Headfront"),
        "SessionEnded": EventExplanation(
            plainName: "Stopped using Headfront for a while",
            properties: ["duration": "How long that stretch of using Headfront lasted."]
        )
    ]
}
