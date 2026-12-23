import Foundation
import MigraineLog

// The file's form, apart from what the store gives: a dictionary keyed by anything but strings
// encodes in JSON as one array of keys and values in turn, which a reader of the bytes can't tell
// apart, so each kind and its model is a pair of named fields. An earlier version kept one model, of
// migraines, as the whole file.
// The hunches' alert records ride in the same file as the kinds' (HighRiskAlert), sealed the same
// way and read at the same time, so a file that can't be read for now holds back both, and one
// written by a version before hunches reads as none sent. Rejected: a file of their own (a second key
// read and a second write a risk), and the defaults (when a hunch held is health data).
// The No answers ride here too, apart from each kind's model: the answer handler adds one while
// the service may be fitting a model, and the store's keep(_:) reads them back before it writes, so
// neither writer drops the other's. A confirmed "not having one" at an hour is health data.
/// Each kind's model as the store seals it, when a notification of each hunch last went out, and
/// the hours the person answered No to a question about each kind:
/// `{"models": [{"kind": …, "model": …}, …], "hunchAlerts": [{"hunch": …, "sent": …}, …],
/// "negativeAnswers": [{"kind": …, "hours": […]}, …]}`, or one model alone, which an earlier
/// version kept and which reads as the migraine's.
struct StoredMigraineModels: Hashable, Sendable, Codable {
    /// Each kind's model.
    let models: [PainKind.Category: StoredMigraineModel]
    /// When a notification that each hunch holds last went out, by the hunch's identifier.
    let hunchAlerts: [UUID: Date]
    /// The hours the person answered No about, by kind, earliest first.
    let negativeAnswers: [PainKind.Category: [Date]]

    /// The file of `models`, `hunchAlerts` and `negativeAnswers`, none unless given.
    init(
        _ models: [PainKind.Category: StoredMigraineModel],
        hunchAlerts: [UUID: Date] = [:],
        negativeAnswers: [PainKind.Category: [Date]] = [:]
    ) {
        self.models = models
        self.hunchAlerts = hunchAlerts
        self.negativeAnswers = negativeAnswers
    }

    private enum CodingKeys: String, CodingKey {
        case models
        case hunchAlerts
        case negativeAnswers
    }

    /// One kind and the hours its questions were answered No, as the file holds them.
    private struct NegativeAnswers: Codable {
        let kind: PainKind.Category
        let hours: [Date]
    }

    /// One kind and its model, as the file holds it.
    private struct Pair: Codable {
        let kind: PainKind.Category
        let model: StoredMigraineModel
    }

    /// One hunch and when its notification last went out, as the file holds it.
    private struct HunchAlert: Codable {
        let hunch: UUID
        let sent: Date
    }

    // A file of one model has no "models" field: it is the model's own fields. Keeping it as the
    // migraine's, alert record and all, is what keeps an update from sending a second alert the day
    // it is installed. A later kind this version can't read fails the whole file, as a damaged model
    // does, rather than drop that kind's alert record unseen.
    /// The models `decoder` holds, or the migraine's alone when it holds one model.
    ///
    /// - Throws: What decoding a kind or a ``StoredMigraineModel`` throws.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.contains(.models) else {
            models = [PainKind.migraine.category: try StoredMigraineModel(from: decoder)]
            hunchAlerts = [:]
            negativeAnswers = [:]
            return
        }
        let pairs = try container.decode([Pair].self, forKey: .models)
        models = Dictionary(pairs.map { ($0.kind, $0.model) }, uniquingKeysWith: { _, later in later })
        let alerts = try container.decodeIfPresent([HunchAlert].self, forKey: .hunchAlerts) ?? []
        hunchAlerts = Dictionary(alerts.map { ($0.hunch, $0.sent) }, uniquingKeysWith: { _, later in later })
        let answers = try container.decodeIfPresent([NegativeAnswers].self, forKey: .negativeAnswers) ?? []
        negativeAnswers = Dictionary(answers.map { ($0.kind, $0.hours) }, uniquingKeysWith: { _, later in later })
    }

    // In the categories' order and the hunches' identifiers', so the same records seal to the same
    // text; no hunch or answer field at all with none, so a file without them reads as it did
    // before them.
    /// Writes each kind and its model, then each hunch's alert record, then each kind's No answers.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let pairs = models.keys.sorted().compactMap { kind in models[kind].map { Pair(kind: kind, model: $0) } }
        try container.encode(pairs, forKey: .models)
        if !hunchAlerts.isEmpty {
            let alerts = hunchAlerts.keys.sorted { $0.uuidString < $1.uuidString }.compactMap { hunch in
                hunchAlerts[hunch].map { HunchAlert(hunch: hunch, sent: $0) }
            }
            try container.encode(alerts, forKey: .hunchAlerts)
        }
        if !negativeAnswers.isEmpty {
            let answers = negativeAnswers.keys.sorted().compactMap { kind in
                negativeAnswers[kind].map { NegativeAnswers(kind: kind, hours: $0) }
            }
            try container.encode(answers, forKey: .negativeAnswers)
        }
    }
}
