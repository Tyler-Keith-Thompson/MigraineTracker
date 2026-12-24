public import SharingRecord

/// A feature flag check as PostHog answered it, read back from the record of what was shared to show
/// a person: what it is in plain words, and each member sent with its value and what it means.
public struct SentFlagCheck: Sendable, Equatable {
    /// What the check is, as a person would say it.
    public let plainName: String
    /// Every member sent, in the order ``memberMeanings`` lists them, then any other by name.
    public let fields: [SharedField]

    /// The check `item` recorded, as its JSON reads.
    ///
    /// An item whose JSON isn't an object has no fields; the raw JSON still shows what was sent.
    ///
    /// - Parameter item: A feature flag check sent to PostHog.
    public init(_ item: SharedItem) {
        plainName = "Checked which features are on"
        guard let object = SentValue.object(in: item.json) else {
            fields = []
            return
        }
        let known = Self.memberMeanings.map(\.name).filter { object[$0] != nil }
        let others = object.keys.filter { name in !Self.memberMeanings.contains { $0.name == name } }.sorted()
        fields = (known + others).map { name in
            SharedField(
                name: name,
                value: object[name]?.text ?? "",
                meaning: Self.memberMeanings.first { $0.name == name }?.meaning ?? "Headfront has no words for this yet."
            )
        }
    }

    // Beside FlagsRequest's coding keys, which the tests read against it, so a member added to what
    // is sent can't go without its words.
    /// What each member of a check sent to PostHog means, in the order a check shows them.
    public static let memberMeanings: [(name: String, meaning: String)] = [
        ("distinct_id", "The anonymous ID your usage events go under, drawn at random on this device, so PostHog can answer the same way each time."),
        ("api_key", "Headfront's project at PostHog. Every copy of Headfront sends the same one; it says nothing about you."),
        ("geoip_disable", "Always true: PostHog is told not to look up where the request came from.")
    ]
}
