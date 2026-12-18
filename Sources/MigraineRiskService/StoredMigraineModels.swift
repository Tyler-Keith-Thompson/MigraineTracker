import Foundation
import MigraineLog

// The file's form, apart from what the store gives: a dictionary keyed by anything but strings
// encodes in JSON as one array of keys and values in turn, which a reader of the bytes can't tell
// apart, so each kind and its model is a pair of named fields. An earlier version kept one model, of
// migraines, as the whole file.
/// Each kind's model as the store seals it: `{"models": [{"kind": …, "model": …}, …]}`, or one model
/// alone, which an earlier version kept and which reads as the migraine's.
struct StoredMigraineModels: Hashable, Sendable, Codable {
    /// Each kind's model.
    let models: [PainKind.Category: StoredMigraineModel]

    /// The file of `models`.
    init(_ models: [PainKind.Category: StoredMigraineModel]) {
        self.models = models
    }

    private enum CodingKeys: String, CodingKey {
        case models
    }

    /// One kind and its model, as the file holds it.
    private struct Pair: Codable {
        let kind: PainKind.Category
        let model: StoredMigraineModel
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
            return
        }
        let pairs = try container.decode([Pair].self, forKey: .models)
        models = Dictionary(pairs.map { ($0.kind, $0.model) }, uniquingKeysWith: { _, later in later })
    }

    // In the categories' order, so the same models seal to the same text.
    /// Writes each kind and its model.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let pairs = models.keys.sorted().compactMap { kind in models[kind].map { Pair(kind: kind, model: $0) } }
        try container.encode(pairs, forKey: .models)
    }
}
