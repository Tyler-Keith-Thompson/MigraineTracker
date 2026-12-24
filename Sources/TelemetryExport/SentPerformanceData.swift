public import SharingRecord
import Telemetry

/// An export of performance data as Axiom took it, read back from the record of what was shared to
/// show a person: what it is in plain words, and each value sent, by where it stands in the export,
/// with what it means.
///
/// The record holds the export's values as JSON, as the request went in OTLP's protobuf encoding;
/// see `SharedItem.Kind.isRecordedAsSent`.
public struct SentPerformanceData: Sendable, Equatable {
    /// What the export is, as a person would say it ("How long 3 pieces of Headfront's work took").
    public let plainName: String
    /// Every value sent, named by its path in the export (`spans[1].name`,
    /// `metrics[2].points[1].dimensions.stage`), each object's members in the order
    /// ``memberMeanings`` lists them, then any other by name.
    public let fields: [SharedField]

    /// The export `item` recorded, as its JSON reads.
    ///
    /// An item whose JSON isn't an object reads as "Performance data" with no fields; the values
    /// written as JSON still show what was sent.
    ///
    /// - Parameter item: Performance data sent to Axiom.
    public init(_ item: SharedItem) {
        guard let object = SentValue.object(in: item.json) else {
            plainName = "Performance data"
            fields = []
            return
        }
        if case .array(let spans)? = object["spans"] {
            plainName = spans.count == 1
                ? "How long 1 piece of Headfront's work took"
                : "How long \(spans.count) pieces of Headfront's work took"
        } else if object["metrics"] != nil {
            plainName = "How often and how long Headfront's work ran"
        } else {
            plainName = "Performance data"
        }
        fields = Self.fields(of: .object(object), path: "", pattern: "")
    }

    /// What a member with no words says.
    static let unexplained = "Headfront has no words for this yet."

    // Each path's numbers in brackets are dropped to find its words: `spans[3].name` reads as
    // `spans[].name`. Beside the readable form's members, which the tests read against it, so a
    // value added to what is sent can't go without its words.
    /// What each value of an export means, by its path with the array positions left out, in the
    /// order an export shows them.
    public static let memberMeanings: [(name: String, meaning: String)] =
        resourceMeanings
        + [("scope", "The part of the app that measured it: Headfront.")]
        + spanMeanings
        + TelemetryAttribute.allCases.map { ("spans[].attributes.\($0.rawValue)", $0.meaning) }
        + metricMeanings
        + TelemetryAttribute.allCases.map { ("metrics[].points[].dimensions.\($0.rawValue)", $0.meaning) }

    private static let resourceMeanings: [(name: String, meaning: String)] = [
        ("resource.service.name", "The app's name, Headfront, sent with every export."),
        ("resource.app.version", "Headfront's version and build."),
        ("resource.os.version", "The system's name and version."),
        ("resource.device.family", "The kind of device: iPhone, iPad, Apple Watch or Mac, never the model.")
    ]

    private static let spanMeanings: [(name: String, meaning: String)] = [
        ("spans[].name", "The piece of work Headfront timed, by its name in the app."),
        ("spans[].traceId", "A random number shared by the timings of one task, so they can be read together. It isn't linked to you."),
        ("spans[].spanId", "A random number naming this timing within its task."),
        ("spans[].parentSpanId", "The random number of the timing this one ran inside."),
        ("spans[].kind", "Always internal: work Headfront did itself."),
        ("spans[].start", "When the work began, in UTC."),
        ("spans[].end", "When it ended, in UTC."),
        ("spans[].status", "How it ended: ok, error, or unset when the work said neither.")
    ]

    private static let metricMeanings: [(name: String, meaning: String)] = [
        ("metrics[].name", "What was measured: stage.duration, how long a piece of work took, or stage.failures, how often it failed."),
        ("metrics[].kind", "counter for a count, timer for durations."),
        ("metrics[].unit", "1 for a count, ms for milliseconds."),
        ("metrics[].points[].start", "When the stretch of time it covers began, in UTC."),
        ("metrics[].points[].end", "When that stretch ended, in UTC."),
        ("metrics[].points[].value", "How many times it happened then."),
        ("metrics[].points[].count", "How many times the work ran then."),
        ("metrics[].points[].sum", "How long those runs took in all, in milliseconds."),
        ("metrics[].points[].min", "The shortest of them, in milliseconds."),
        ("metrics[].points[].max", "The longest of them, in milliseconds.")
    ]

    /// The fields of `value`, which stands at `path` and reads as `pattern` without its positions.
    private static func fields(of value: SentValue, path: String, pattern: String) -> [SharedField] {
        switch value {
        case .object(let members):
            return ordered(members.keys, under: pattern).flatMap { name in
                members[name].map { fields(of: $0, path: joined(path, name), pattern: joined(pattern, name)) } ?? []
            }
        case .array(let values):
            return values.enumerated().flatMap { offset, element in
                fields(of: element, path: "\(path)[\(offset + 1)]", pattern: "\(pattern)[]")
            }
        default:
            let meaning = memberMeanings.first { $0.name == pattern }?.meaning ?? unexplained
            return [SharedField(name: path, value: value.text, meaning: meaning)]
        }
    }

    /// `names`, the members of an object at `pattern`, in the order their words are listed, then any
    /// other by name.
    private static func ordered(_ names: some Collection<String>, under pattern: String) -> [String] {
        let listed = memberMeanings.map(\.name)
        func position(_ name: String) -> Int? {
            let full = joined(pattern, name)
            return listed.firstIndex { $0 == full || $0.hasPrefix(full + ".") || $0.hasPrefix(full + "[") }
        }
        return names.sorted { first, second in
            switch (position(first), position(second)) {
            case let (first?, second?): first < second
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): first < second
            }
        }
    }

    private static func joined(_ path: String, _ name: String) -> String {
        path.isEmpty ? name : "\(path).\(name)"
    }
}

extension TelemetryAttribute {
    // A switch over every case, so an attribute added to the list doesn't compile without its words.
    /// What the attribute means, in one plain sentence.
    fileprivate var meaning: String {
        switch self {
        case .stage: "The piece of work, by its name in the app."
        case .outcome: "How it ended: success, failure or cancelled."
        case .errorCase: "The kind of error it ended with, by its name in Headfront's code, never what the error said."
        case .appVersion: "Headfront's version and build."
        case .osVersion: "The system's name and version."
        case .deviceFamily: "The kind of device: iPhone, iPad, Apple Watch or Mac, never the model."
        }
    }
}
