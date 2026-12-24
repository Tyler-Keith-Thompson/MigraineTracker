public import SharingRecord

/// A usage event as PostHog took it, read back from the record of what was shared to show a
/// person: what they did in plain words, and each member sent with its value and what it means.
public struct SentUsageEvent: Sendable, Equatable {
    /// What the person did, as they would say it, or the event's name when the app has no words for
    /// it.
    public let plainName: String
    /// Every member sent: the event's name, the anonymous ID, the time and the event's identifier,
    /// then the event's own properties by name, then those Headfront and PostHog add, by name.
    public let fields: [SharedField]

    /// The event `item` recorded, as its JSON reads.
    ///
    /// An item whose JSON isn't an event object reads as "A usage event" with no fields; the raw
    /// JSON still shows what was sent.
    ///
    /// - Parameter item: An item sent to PostHog.
    public init(_ item: SharedItem) {
        guard let object = SentValue.object(in: item.json), case .string(let name)? = object["event"] else {
            plainName = "A usage event"
            fields = []
            return
        }
        let explanation = EventExplanation.ofEvent(named: Self.eventName(sentAs: name))
        plainName = explanation?.plainName ?? name
        let envelope = Self.envelope.compactMap { member in
            object[member].map { SharedField(name: member, value: $0.text, meaning: Self.meaning(of: member)) }
        }
        var properties: [String: SentValue] = [:]
        if case .object(let sent)? = object["properties"] {
            properties = sent
        }
        let own = properties.keys.filter { !$0.hasPrefix("$") }.sorted()
        let added = properties.keys.filter { $0.hasPrefix("$") }.sorted()
        fields = envelope
            + own.map { SharedField(name: $0, value: properties[$0]?.text ?? "", meaning: explanation?.properties[$0] ?? Self.unexplained) }
            + added.map { SharedField(name: $0, value: properties[$0]?.text ?? "", meaning: Self.meaning(of: $0)) }
    }

    /// The members of the event object around its properties, in the order they show.
    private static let envelope = ["event", "distinct_id", "timestamp", "uuid"]

    /// What a member with no words says.
    private static let unexplained = "Headfront has no words for this yet."

    // PostHogBatchEncoder sends a screen view as PostHog's own `$screen`.
    /// The name of the app's event PostHog took as `name`.
    private static func eventName(sentAs name: String) -> String {
        name == "$screen" ? PostHogBatchEncoder.screenViewed : name
    }

    /// What `member`, one PostHog reads or Headfront adds to every event, means.
    private static func meaning(of member: String) -> String {
        PostHogBatchEncoder.memberMeanings[member] ?? unexplained
    }
}
