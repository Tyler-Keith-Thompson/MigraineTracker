import MigrainePrediction
import MigraineLog

/// What the home screen shows and speaks for the risk of the person's main kind of pain: the level in
/// words, what decided it, and all of it as one sentence for VoiceOver; or, before there is a risk,
/// what it waits for. Each names the kind: "High migraine risk", "High joint pain risk".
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

    /// The label for the risk of `kind`.
    ///
    /// - Parameters:
    ///   - risk: The risk to describe.
    ///   - kind: The kind of pain it is the risk of.
    init(_ risk: MigraineRisk, of kind: PainKind) {
        let basis = "Learned from the \(kind.counted(risk.migrainesLogged)) you've logged."
        let title = risk.level.title(of: kind)
        symbolName = risk.level.symbolName
        self.title = title
        details = [Self.span, basis]
        accessibilityLabel = "\(title) for the next 24 hours. \(basis)"
    }

    // Before the model fits there is no risk at all, and the words say plainly, in the title's large
    // type, what the person can do to get one: how many more migraines to log. The rarer wait for the
    // history's hours before them goes under the section's name, like the other waits.
    /// The label while no model of `kind` can be fitted for want of `missing`.
    ///
    /// - Parameters:
    ///   - missing: What the history lacks.
    ///   - kind: The kind of pain the model is of.
    init(_ missing: InsufficientData, of kind: PainKind) {
        switch missing {
        case .migraines(let remaining):
            let sentence = "Log \(kind.counted(more: remaining)) and Headfront will start estimating your risk."
            self.init(symbolName: nil, title: sentence, details: [], accessibilityLabel: sentence)
        case .migraineHours:
            let hours = LogisticRegression.minimumMigraineHours
            let detail = "Headfront will start estimating your risk once it has \(hours) hours of weather "
                + "from the days before your \(kind.plural)."
            self.init(symbolName: nil, title: "\(kind.title) risk", details: [detail], accessibilityLabel: "\(kind.title) risk. \(detail)")
        }
    }

    // The words say what the risk waits for rather than that something is wrong.
    /// The label when the history holds no weather reading recent enough to tell the risk of `kind`
    /// from.
    ///
    /// - Parameter kind: The kind of pain it is the risk of.
    static func noRecentWeather(of kind: PainKind) -> MigraineRiskLabel {
        let detail = "It shows once weather data for the last 3 hours is in."
        return MigraineRiskLabel(symbolName: nil, title: "\(kind.title) risk", details: [detail], accessibilityLabel: "\(kind.title) risk. \(detail)")
    }

    /// The label when the history or the log couldn't be read for the risk of `kind`.
    ///
    /// - Parameter kind: The kind of pain it is the risk of.
    static func unavailable(of kind: PainKind) -> MigraineRiskLabel {
        let detail = "The risk couldn't be worked out. It tries again when new weather data comes in."
        return MigraineRiskLabel(symbolName: nil, title: "\(kind.title) risk", details: [detail], accessibilityLabel: "\(kind.title) risk. \(detail)")
    }

    /// The label of `assessment`, the risk of `kind`.
    ///
    /// - Parameters:
    ///   - assessment: What working out the risk came to.
    ///   - kind: The kind of pain it is the risk of.
    init(_ assessment: RiskAssessment, of kind: PainKind) {
        switch assessment {
        case .risk(let risk): self.init(risk, of: kind)
        case .insufficientData(let missing): self.init(missing, of: kind)
        case .noRecentWeather: self = .noRecentWeather(of: kind)
        case .unavailable: self = .unavailable(of: kind)
        }
    }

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
    var symbolName: String {
        switch self {
        case .low: "checkmark.circle"
        case .moderate: "exclamationmark.circle"
        case .high: "exclamationmark.triangle.fill"
        }
    }

    /// The level of the risk of `kind` in words: "High migraine risk", "Low joint pain risk".
    func title(of kind: PainKind) -> String {
        switch self {
        case .low: "Low \(kind.name) risk"
        case .moderate: "Moderate \(kind.name) risk"
        case .high: "High \(kind.name) risk"
        }
    }
}
