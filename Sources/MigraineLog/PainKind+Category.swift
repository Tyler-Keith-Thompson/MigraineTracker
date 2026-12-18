import Foundation

// Nested in PainKind and kept in the log rather than in MigrainePrediction: it is a fact about
// kinds of pain (which entries are one kind), the prediction module knows no kind of pain, and
// every reader of it (the risk service, Home, the watch's report) already imports the log.
// "Category" for the kinds grouped by what they are, the joint and the spelling of a name aside.
// Rejected: a top-level PainCategory, a second name beside PainKind for readers to find; and a
// PainKind with its own equality, which would make two entries of joint pain in the hands and in
// the knees equal everywhere, not only where a model is fitted.
extension PainKind {
    /// The kinds of pain one model of the risk is fitted for: a kind with where joint pain is left
    /// out, so joint pain anywhere is one category, and the name of another kind compared without
    /// regard to case or whitespace, so "Sinus pain" and "sinus  Pain" are one.
    ///
    /// Two categories are equal when they are the same kind, and for another kind when their names
    /// are the same once case-folded and stripped of whitespace. Categories order as the kinds are
    /// listed (migraine, headache, joint pain, back pain), then other kinds by their folded names.
    public struct Category: Sendable, Hashable, Comparable {
        /// The kind the category's words name: a migraine, a headache, joint pain with no location,
        /// back pain, or another kind under the name of the entry it was made from.
        public let kind: PainKind
        /// What the category is compared by.
        private let key: CategoryKey

        /// The category of `kind`.
        fileprivate init(_ kind: PainKind) {
            switch kind {
            case .migraine:
                self.kind = .migraine
                key = .migraine
            case .headache:
                self.kind = .headache
                key = .headache
            case .jointPain:
                self.kind = .jointPain(nil)
                key = .jointPain
            case .backPain:
                self.kind = .backPain
                key = .backPain
            case .other(let name):
                self.kind = kind
                key = .other(name.folded)
            }
        }

        public static func == (lhs: Category, rhs: Category) -> Bool {
            lhs.key == rhs.key
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(key)
        }

        public static func < (lhs: Category, rhs: Category) -> Bool {
            lhs.key < rhs.key
        }
    }

    /// The category one model of the risk is fitted for: this kind, wherever joint pain is.
    public var category: Category {
        Category(self)
    }
}

extension PainKind.Category {
    // Each category named by the first of its entries, so a list read newest first names a kind the
    // way the person spelled it last.
    /// The categories of `entries`, each once, in the order categories sort in.
    ///
    /// - Parameter entries: The entries, in any order.
    /// - Returns: Each category an entry is of, named by the kind of the first entry of it.
    /// - Complexity: O(*n* + *k* log *k*), where *n* is the number of entries and *k* the number of
    ///   categories among them.
    public static func present(in entries: some Sequence<MigraineEntry>) -> [PainKind.Category] {
        var seen = Set<PainKind.Category>()
        return entries.map(\.kind.category).filter { seen.insert($0).inserted }.sorted()
    }
}

// Written as its kind (PainKind+Codable), so a reader of the bytes sees which kind, as for an entry.
extension PainKind.Category: Codable {
    /// The category of the kind `decoder` holds.
    ///
    /// - Throws: What decoding a ``PainKind`` throws.
    public init(from decoder: any Decoder) throws {
        self = try PainKind(from: decoder).category
    }

    /// Writes the category's kind.
    public func encode(to encoder: any Encoder) throws {
        try kind.encode(to: encoder)
    }
}

// At file scope rather than in Category, which is itself nested in PainKind. The cases are in the
// order the categories sort in; Comparable is synthesized from it.
/// What a category is compared by.
private enum CategoryKey: Hashable, Comparable {
    case migraine
    case headache
    case jointPain
    case backPain
    /// Another kind, by its folded name.
    case other(String)
}

extension PainName {
    // Case-folded, the Unicode way of comparing without case, rather than lowercased; every
    // whitespace character dropped, so a space typed twice or left out ("Sinuspain") names the same
    // kind.
    // Rejected: collapsing runs of whitespace into one space, which would keep "sinuspain" apart
    // from "sinus pain", though the person meant one kind.
    /// The name as categories compare it: case-folded, with no whitespace. Two names of one
    /// ``PainKind/Category`` fold to the same string.
    package var folded: String {
        let folded = description.folding(options: .caseInsensitive, locale: nil)
        return String(folded.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) })
    }
}
