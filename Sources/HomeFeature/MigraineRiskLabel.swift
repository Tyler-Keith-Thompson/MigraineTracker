import MigrainePrediction

/// What the home screen shows and speaks for the migraine risk: the level in words, what decided it,
/// and all of it as one sentence for VoiceOver; or, before there is a risk, what it waits for.
struct MigraineRiskLabel: Equatable {
    /// The SF Symbol drawn beside the level, or `nil` when there's no level to show. It only
    /// decorates: the words say the same.
    let symbolName: String?
    /// The level in words, "High migraine risk", or what the section is when there's none.
    let title: String
    /// The lines under the title: the span the risk is for and what decided it, or why there's no
    /// risk to show.
    let details: [String]
    /// The title and the details as one sentence for VoiceOver.
    let accessibilityLabel: String

    /// The label for `risk`.
    ///
    /// - Parameter risk: The risk to describe.
    init(_ risk: MigraineRisk) {
        let basis = "Learned from the \(risk.migrainesLogged) migraines you've logged."
        symbolName = risk.level.symbolName
        title = risk.level.title
        details = [Self.span, basis]
        accessibilityLabel = "\(risk.level.title) for the next 24 hours. \(basis)"
    }

    // Before the model fits there is no risk at all, and the words say plainly, in the title's large
    // type, what the person can do to get one: how many more migraines to log. The rarer wait for the
    // history's hours before them goes under the section's name, like the other waits.
    /// The label while no model can be fitted for want of `missing`.
    ///
    /// - Parameter missing: What the history lacks.
    init(_ missing: InsufficientData) {
        switch missing {
        case .migraines(let remaining):
            let migraines = remaining == 1 ? "1 more migraine" : "\(remaining) more migraines"
            let sentence = "Log \(migraines) and Headfront will start estimating your risk."
            self.init(symbolName: nil, title: sentence, details: [], accessibilityLabel: sentence)
        case .migraineHours:
            let hours = LogisticRegression.minimumMigraineHours
            let detail = "Headfront will start estimating your risk once it has \(hours) hours of weather "
                + "from the days before your migraines."
            self.init(symbolName: nil, title: "Migraine risk", details: [detail], accessibilityLabel: "Migraine risk. \(detail)")
        }
    }

    // The words say what the risk waits for rather than that something is wrong.
    /// The label when the history holds no weather reading recent enough to tell the risk from.
    static let noRecentWeather = MigraineRiskLabel(
        symbolName: nil,
        title: "Migraine risk",
        details: ["It shows once weather data for the last 3 hours is in."],
        accessibilityLabel: "Migraine risk. It shows once weather data for the last 3 hours is in."
    )

    /// The label when the history or the migraine log couldn't be read.
    static let unavailable = MigraineRiskLabel(
        symbolName: nil,
        title: "Migraine risk",
        details: ["The risk couldn't be worked out. It tries again when new weather data comes in."],
        accessibilityLabel: "Migraine risk. The risk couldn't be worked out. It tries again when new weather data comes in."
    )

    private init(symbolName: String?, title: String, details: [String], accessibilityLabel: String) {
        self.symbolName = symbolName
        self.title = title
        self.details = details
        self.accessibilityLabel = accessibilityLabel
    }

    /// The span every risk is for.
    private static let span = "For the next 24 hours."
}

extension RiskLevel {
    // A shape for each level, so they differ by more than their words: a check for low, a circled
    // mark for moderate, and a filled warning sign for high.
    /// The SF Symbol drawn for this level.
    fileprivate var symbolName: String {
        switch self {
        case .low: "checkmark.circle"
        case .moderate: "exclamationmark.circle"
        case .high: "exclamationmark.triangle.fill"
        }
    }

    /// The level in words.
    fileprivate var title: String {
        switch self {
        case .low: "Low migraine risk"
        case .moderate: "Moderate migraine risk"
        case .high: "High migraine risk"
        }
    }
}
