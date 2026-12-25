import Foundation

// Here rather than in each screen: Home, History, Settings and the watch all name a kind, and four
// copies of each phrase could drift apart. The app is written in English only.
extension PainKind {
    /// The kind as a noun inside a sentence: "migraine", "joint pain in the knees", or the name the
    /// person gave it, as they wrote it.
    public var name: String {
        switch self {
        case .migraine: "migraine"
        case .headache: "headache"
        case .jointPain(let location): location?.phrase.map { "joint pain \($0)" } ?? "joint pain"
        case .backPain: "back pain"
        case .other(let name): name.description
        }
    }

    /// The kind as the object of a sentence, with the article it takes: "a migraine", "a headache",
    /// "joint pain in the knees", "sinus pain".
    public var nounPhrase: String {
        switch self {
        case .migraine, .headache: "a \(name)"
        case .jointPain, .backPain, .other: name
        }
    }

    /// The kind at the start of a sentence or as a title: "Migraine", "Joint pain in the knees",
    /// "Sinus pain".
    public var title: String {
        name.prefix(1).uppercased() + name.dropFirst()
    }

    /// What the person says when the pain starts, as the button that logs it reads: "I have a
    /// migraine", "I have joint pain in my knees", "I have sinus pain".
    public var firstPerson: String {
        switch self {
        case .migraine: "I have a migraine"
        case .headache: "I have a headache"
        case .jointPain(let location): location?.firstPersonPhrase.map { "I have joint pain \($0)" } ?? "I have joint pain"
        case .backPain: "I have back pain"
        case .other(let name): "I have \(name.description)"
        }
    }

    // "Episodes of" for the kinds that aren't counted as things: "3 joint pains" reads wrong.
    /// `count` entries of the kind: "3 migraines", "1 headache", "2 episodes of joint pain".
    ///
    /// - Parameter count: How many entries.
    public func counted(_ count: Int) -> String {
        switch self {
        case .migraine: count == 1 ? "1 migraine" : "\(count) migraines"
        case .headache: count == 1 ? "1 headache" : "\(count) headaches"
        case .jointPain, .backPain, .other: count == 1 ? "1 episode of \(name)" : "\(count) episodes of \(name)"
        }
    }

    /// `count` more entries of the kind: "3 more migraines", "1 more headache", "2 more episodes of
    /// joint pain".
    ///
    /// - Parameter count: How many more entries.
    public func counted(more count: Int) -> String {
        switch self {
        case .migraine: count == 1 ? "1 more migraine" : "\(count) more migraines"
        case .headache: count == 1 ? "1 more headache" : "\(count) more headaches"
        case .jointPain, .backPain, .other: count == 1 ? "1 more episode of \(name)" : "\(count) more episodes of \(name)"
        }
    }

    /// The kind's entries, uncounted, as a noun inside a sentence: "migraines", "headaches",
    /// "episodes of joint pain".
    public var plural: String {
        switch self {
        case .migraine: "migraines"
        case .headache: "headaches"
        case .jointPain, .backPain, .other: "episodes of \(name)"
        }
    }
}

extension JointLocation {
    /// Where, after "joint pain": "in the knees", or nil for joints the cases don't name.
    fileprivate var phrase: String? {
        switch self {
        case .hands: "in the hands"
        case .knees: "in the knees"
        case .hips: "in the hips"
        case .back: "in the back"
        case .other: nil
        }
    }

    /// Where, after "I have joint pain": "in my knees", or nil for joints the cases don't name.
    fileprivate var firstPersonPhrase: String? {
        switch self {
        case .hands: "in my hands"
        case .knees: "in my knees"
        case .hips: "in my hips"
        case .back: "in my back"
        case .other: nil
        }
    }

    /// Where, as a button that picks it reads: "Hands", "Somewhere else".
    public var title: String {
        switch self {
        case .hands: "Hands"
        case .knees: "Knees"
        case .hips: "Hips"
        case .back: "Back"
        case .other: "Somewhere else"
        }
    }
}
