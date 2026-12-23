import MigraineLog

extension PainKind {
    /// The kind as the object of a sentence, "whether you have …", "can bring on …": "a migraine",
    /// "a headache", "joint pain".
    var withArticle: String {
        switch self {
        case .migraine, .headache: "a \(name)"
        case .jointPain, .backPain, .other: name
        }
    }
}
