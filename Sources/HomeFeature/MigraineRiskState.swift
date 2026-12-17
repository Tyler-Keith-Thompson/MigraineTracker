import MigrainePrediction

/// What the home screen's risk section shows: a case for each answer, and nothing while the first
/// is worked out.
enum MigraineRiskState: Equatable {
    /// The risk is being worked out; the section shows nothing, so the screen doesn't flicker.
    case waiting
    /// The risk for the next 24 hours.
    case risk(MigraineRisk)
    /// No weather reading is recent enough to tell the risk from.
    case noRecentWeather
    /// The history or the migraine log couldn't be read.
    case unavailable

    /// The state `assessment` puts the section in.
    init(_ assessment: RiskAssessment) {
        switch assessment {
        case .risk(let risk): self = .risk(risk)
        case .noRecentWeather: self = .noRecentWeather
        case .unavailable: self = .unavailable
        }
    }

    /// Whether the section shows a risk, under which the offer of a notification goes.
    var showsRisk: Bool {
        if case .risk = self { true } else { false }
    }
}
