/// A summary for a ``SummaryWriter`` to write: its facts, one plain statement each, and the
/// template's sentences, which say them already and stand in whenever a writer's words can't.
public struct SummaryDraft: Hashable, Sendable {
    /// The facts, each a plain statement in the person's units.
    public let facts: [String]
    /// The template's sentences, which say every fact and nothing more.
    public let template: String

    /// A draft as given.
    ///
    /// - Parameters:
    ///   - facts: The facts, each a plain statement in the person's units.
    ///   - template: The template's sentences, which say every fact and nothing more.
    public init(facts: [String], template: String) {
        self.facts = facts
        self.template = template
    }

    // A number is the fact most easily changed and least easily caught, so the words must carry the
    // template's numbers in the template's order, each beside the same word or unit ("18 °F", "6
    // hours") or after the same month ("Dec 18"): the same numbers in other roles ("6 °F over 18
    // hours") or another order (15 hours and 6 swapped between two sentences) say something else.
    // Every month name and unit symbol the template writes appears as often, and no other, so a
    // date or a unit can't change apart from its number. A cause, a trigger or an aura is a claim
    // the template never makes: the screen shows what came before, not why, and not everyone has
    // auras. Rejected: comparing the words' meaning with the template's, which the device can't
    // check without another model; the numbers as a set (swapped or repeated numbers passed).
    /// Whether `words` may stand for the template: not blank, holding the template's numbers in its
    /// order, each with the same month before it or word or unit after it and no other number, every
    /// month name and unit symbol as often as the template, and naming no cause, trigger or aura the
    /// template doesn't.
    ///
    /// - Complexity: O(*n*) for *n* characters of the template and the words.
    public func accepts(_ words: String) -> Bool {
        guard !words.allSatisfy(\.isWhitespace) else { return false }
        let claims = Self.claims(in: words).subtracting(Self.claims(in: template))
        return Self.quantities(in: words) == Self.quantities(in: template)
            && Self.markers(in: words) == Self.markers(in: template)
            && claims.isEmpty
    }

    /// The words a writer may not bring in: a cause, a trigger, an aura.
    static let claimWords: Set<String> = [
        "aura", "auras", "cause", "caused", "causes", "causing", "trigger", "triggered", "triggering", "triggers"
    ]

    /// The unit symbols a summary may write: pressures, temperatures, speeds and the percent sign.
    static let unitSymbols: Set<String> = ["inHg", "hPa", "mbar", "kPa", "mmHg", "°F", "°C", "km/h", "mph", "%"]

    /// The month names a summary may write, short and whole.
    static let monthNames: Set<String> = [
        "Jan", "January", "Feb", "February", "Mar", "March", "Apr", "April", "May", "Jun", "June", "Jul", "July",
        "Aug", "August", "Sep", "Sept", "September", "Oct", "October", "Nov", "November", "Dec", "December"
    ]

    /// Every number written in `text`, in order, its digits with the separators inside it, after the
    /// month before it or else before the word or unit after it: "Dec 18", "18 °F", "6 hours",
    /// "29.65 inHg", "1,013".
    static func quantities(in text: String) -> [String] {
        text.matches(of: /(?:\b(?<month>\p{L}+)\.?\s+)?(?<number>\d+(?:[.,]\d+)*)(?:\s*(?<unit>°?\p{L}+(?:\/\p{L}+)?|%))?/)
            .map { match in
                let number = String(match.output.number)
                if let month = match.output.month.map(String.init), monthNames.contains(month) {
                    return "\(month) \(number)"
                }
                return match.output.unit.map { "\(number) \($0)" } ?? number
            }
    }

    /// How often `text` writes each month name and unit symbol.
    static func markers(in text: String) -> [String: Int] {
        text.matches(of: /°?\p{L}+(?:\/\p{L}+)?|%/)
            .map { String($0.output) }
            .filter { monthNames.contains($0) || unitSymbols.contains($0) }
            .reduce(into: [:]) { counts, marker in counts[marker, default: 0] += 1 }
    }

    /// The words of `text`, lowercased, that ``claimWords`` holds.
    static func claims(in text: String) -> Set<String> {
        let words = text.lowercased().split { (character: Character) -> Bool in !character.isLetter }
        return Set(words.map(String.init)).intersection(claimWords)
    }
}
