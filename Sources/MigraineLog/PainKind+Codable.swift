import Foundation

// Keyed by name rather than Swift's synthesized form, whose keys follow the cases' associated values
// ("_0"), so a reader of the bytes sees which kind, and a later kind can't be mistaken for one of
// these: {"kind": "jointPain", "where": "knees"}, {"kind": "other", "name": "Sinus pain"}.
// The preference keeps a kind this way, and the watch and the iPhone send one.
extension PainKind: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind
        case location = "where"
        case name
    }

    /// The kind `decoder` holds, as ``encode(to:)`` wrote it.
    ///
    /// - Throws: `DecodingError` when it names no kind this version knows, a joint location it
    ///   doesn't know, or a name ``PainName`` refuses.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "migraine":
            self = .migraine
        case "headache":
            self = .headache
        case "jointPain":
            self = .jointPain(try container.decodeIfPresent(JointLocation.self, forKey: .location))
        case "backPain":
            self = .backPain
        case "other":
            let text = try container.decode(String.self, forKey: .name)
            do {
                self = .other(name: try PainName(text))
            } catch {
                throw DecodingError.dataCorruptedError(forKey: .name, in: container, debugDescription: "Not a name a kind of pain takes")
            }
        default:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "No kind of pain this version knows")
        }
    }

    /// Writes the kind's name, and where the joint pain is or the name the person gave it.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .migraine:
            try container.encode("migraine", forKey: .kind)
        case .headache:
            try container.encode("headache", forKey: .kind)
        case .jointPain(let location):
            try container.encode("jointPain", forKey: .kind)
            try container.encodeIfPresent(location, forKey: .location)
        case .backPain:
            try container.encode("backPain", forKey: .kind)
        case .other(let name):
            try container.encode("other", forKey: .kind)
            try container.encode(name.description, forKey: .name)
        }
    }
}
