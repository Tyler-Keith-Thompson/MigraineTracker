import MigraineLog

// In the screen rather than beside the filter in the log: these are the history screen's words, its
// own to change, as each screen's are. A log of migraines alone reads as it always has: every kind
// shown and none but migraines logged says "migraines".
extension PainKindFilter {
    /// What the filter shows, as a title: "Migraines", "Headaches", "Episodes of joint pain", or,
    /// with every kind shown and another than migraine logged, "Pain logged".
    ///
    /// - Parameter logHoldsOtherKinds: Whether the log holds a kind other than a migraine.
    package func title(logHoldsOtherKinds: Bool) -> String {
        guard let kind = shownKind(logHoldsOtherKinds: logHoldsOtherKinds) else { return "Pain logged" }
        return kind.plural.prefix(1).uppercased() + kind.plural.dropFirst()
    }

    /// That nothing the filter shows started in a moment: "No migraine started", "No joint pain
    /// started", or, with every kind shown and another than migraine logged, "No pain started".
    ///
    /// - Parameter logHoldsOtherKinds: Whether the log holds a kind other than a migraine.
    package func noneStarted(logHoldsOtherKinds: Bool) -> String {
        guard let kind = shownKind(logHoldsOtherKinds: logHoldsOtherKinds) else { return "No pain started" }
        return "No \(kind.name) started"
    }

    /// That what the filter shows can't be shown, as the charts say it while the log can't be read:
    /// "Migraines can't be shown right now.", "Headaches can't be shown right now.", or, with every
    /// kind shown and another than migraine logged, "Your pain log can't be shown right now."
    ///
    /// - Parameter logHoldsOtherKinds: Whether the log held a kind other than a migraine when it
    ///   was last read.
    package func unknown(logHoldsOtherKinds: Bool) -> String {
        guard shownKind(logHoldsOtherKinds: logHoldsOtherKinds) != nil else { return "Your pain log can't be shown right now." }
        return "\(title(logHoldsOtherKinds: logHoldsOtherKinds)) can't be shown right now."
    }

    /// That the list of what the filter shows can't be shown: "Your migraines can't be shown right
    /// now. Try again later.", "Your headaches …", or, with every kind shown and another than
    /// migraine logged, "Your pain log can't be shown right now. Try again later."
    ///
    /// - Parameter logHoldsOtherKinds: Whether the log held a kind other than a migraine when it
    ///   was last read.
    package func listUnknown(logHoldsOtherKinds: Bool) -> String {
        guard let kind = shownKind(logHoldsOtherKinds: logHoldsOtherKinds) else {
            return "Your pain log can't be shown right now. Try again later."
        }
        return "Your \(kind.plural) can't be shown right now. Try again later."
    }

    /// The one kind the words name: the category picked, or migraines while every kind is shown and
    /// the log holds no other; nil for pain in general.
    private func shownKind(logHoldsOtherKinds: Bool) -> PainKind? {
        switch self {
        case .only(let category): category.kind
        case .all: logHoldsOtherKinds ? nil : .migraine
        }
    }
}
