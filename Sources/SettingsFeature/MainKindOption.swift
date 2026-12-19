import MigraineLog

/// A row of the main kind: one for each kind, joint pain wherever it is.
enum MainKindOption: CaseIterable {
    case migraine
    case headache
    case jointPain
    case backPain
    case other

    /// What the row says.
    var title: String {
        switch self {
        case .migraine: "Migraine"
        case .headache: "Headache"
        case .jointPain: "Joint pain"
        case .backPain: "Back pain"
        case .other: "Other"
        }
    }

    /// Whether `kind` is this row's.
    func holds(_ kind: PainKind) -> Bool {
        switch (self, kind) {
        case (.migraine, .migraine), (.headache, .headache), (.jointPain, .jointPain), (.backPain, .backPain), (.other, .other): true
        default: false
        }
    }

    // Joint pain where the person said, kept when its row is tapped again; joint pain anywhere
    // when it is picked anew, as the row doesn't ask where.
    /// The kind a tap on the row picks, given the one picked now, or nil for Other, which asks for
    /// a name first.
    func kind(keeping current: PainKind) -> PainKind? {
        switch self {
        case .migraine: .migraine
        case .headache: .headache
        case .jointPain: if case .jointPain = current { current } else { .jointPain(nil) }
        case .backPain: .backPain
        case .other: nil
        }
    }
}
