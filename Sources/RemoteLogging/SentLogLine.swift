public import SharingRecord

/// A log line as Axiom took it, read back from the record of what was shared to show a person: what
/// it is in plain words, and each member sent with its value and what it means.
public struct SentLogLine: Sendable, Equatable {
    /// What the line is, as a person would say it ("An error Headfront logged").
    public let plainName: String
    /// Every member sent, in the order ``memberMeanings`` lists them, then any other by name.
    public let fields: [SharedField]

    /// The line `item` recorded, as its JSON reads.
    ///
    /// An item whose JSON isn't an object reads as "A line Headfront logged" with no fields; the raw
    /// JSON still shows what was sent.
    ///
    /// - Parameter item: An item sent to Axiom.
    public init(_ item: SharedItem) {
        guard let object = SentValue.object(in: item.json) else {
            plainName = "A line Headfront logged"
            fields = []
            return
        }
        plainName = switch object["level"] {
        case .string("notice")?: "A notice Headfront logged"
        case .string("error")?: "An error Headfront logged"
        case .string("fault")?: "A fault Headfront logged"
        default: "A line Headfront logged"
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

    // Beside RemoteLogEntry's coding keys, which the tests read against it, so a member added to
    // what is sent can't go without its words.
    /// What each member of a line sent to Axiom means, in the order a line shows them.
    public static let memberMeanings: [(name: String, meaning: String)] = [
        ("level", "How serious it was: notice, error or fault."),
        ("message", "What went wrong, as Headfront wrote it; a value it didn't mark as safe to share shows as <private>."),
        ("subsystem", "The part of Headfront that logged it."),
        ("category", "Which piece of that part logged it."),
        ("_time", "When it was logged, in UTC."),
        ("appVersion", "Headfront's version and build."),
        ("osVersion", "The system's name and version."),
        ("deviceFamily", "The kind of device: iPhone, iPad, Apple Watch or Mac, never the model.")
    ]
}
