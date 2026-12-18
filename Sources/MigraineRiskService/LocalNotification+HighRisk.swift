import MigraineLog

extension LocalNotification {
    // The words say what the risk is and what it comes from, never what to do about it (charter N3).
    // One identifier a kind, so one kind's notification doesn't replace another's still showing; the
    // migraine's is the one it had before the other kinds.
    /// The notification that the risk of `kind` turned high: "High migraine risk", "High joint pain
    /// risk".
    static func highRisk(of kind: PainKind.Category) -> LocalNotification {
        LocalNotification(
            identifier: kind.notificationIdentifier,
            title: "High \(kind.kind.name) risk",
            body: "The air pressure is changing in a way linked to \(kind.kind.plural). The risk is high for the next 24 hours."
        )
    }
}

extension PainKind.Category {
    /// What tells this kind's notification from the others'.
    var notificationIdentifier: String {
        switch kind {
        case .migraine: "highMigraineRisk"
        case .headache: "highHeadacheRisk"
        case .jointPain: "highJointPainRisk"
        case .backPain: "highBackPainRisk"
        // The name folded as the category compares it, so two spellings of one kind replace each
        // other's notification; the identifier only decides which notification a new one replaces.
        case .other(let name): "highRisk:" + name.folded
        }
    }
}
