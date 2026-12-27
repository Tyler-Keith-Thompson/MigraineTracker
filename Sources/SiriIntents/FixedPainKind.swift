#if canImport(AppIntents)
    import AppIntents
    import MigraineLog

    // An enum rather than an entity for these: its cases are in the app's metadata, so Siri knows the
    // phrases that name them from the moment the app is installed, before it was ever opened.
    /// The kinds of pain the app has names for, as Siri and Shortcuts offer them.
    public enum FixedPainKind: String, AppEnum {
        /// A migraine.
        case migraine
        /// A headache that isn't a migraine.
        case headache
        /// Pain in the joints, wherever it is.
        case jointPain
        /// Back pain.
        case backPain

        public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Kind of Pain"
        public static let caseDisplayRepresentations: [FixedPainKind: DisplayRepresentation] = [
            .migraine: "Migraine",
            .headache: "Headache",
            .jointPain: "Joint pain",
            .backPain: "Back pain"
        ]

        /// The log's kind.
        var kind: PainKind {
            switch self {
            case .migraine: .migraine
            case .headache: .headache
            case .jointPain: .jointPain(nil)
            case .backPain: .backPain
            }
        }
    }
#endif
