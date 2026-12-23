import MigraineLog

// Beside the question, as the identifier of the entry a Yes logs is made from it; the iPhone's
// notifications are identified by it too (MigraineRiskService's LocalNotification).
extension PainKind.Category {
    /// What tells this kind's notification from the others'.
    package var notificationIdentifier: String {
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
