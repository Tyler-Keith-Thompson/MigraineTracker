import MigraineLog
import MigrainePrediction
import RiskWords

// One line rather than the main risk's title and details: the main kind's risk is the one the
// screen is for, and a line for each other kind keeps them under it without pushing it off the
// screen. Each line names its kind, so it reads alone, as VoiceOver reads it.
/// What the home screen shows and speaks, in smaller type under the main kind's risk, for the risk
/// of another kind the person has logged: its level, or how many more of it to log, or why it
/// doesn't show yet.
struct KindRiskLabel: Equatable {
    /// The level of the risk, or `nil` when there's no level to show.
    let level: RiskLevel?

    /// The SF Symbol drawn beside the level, or `nil` when there's no level to show. It only
    /// decorates: the words say the same.
    var symbolName: String? { level?.symbolName }
    /// The line: "High headache risk", "Log 4 more episodes of back pain to see your back pain risk."
    let text: String
    /// The line as VoiceOver says it.
    let accessibilityLabel: String

    /// The line for `assessment`, the risk of `kind`.
    ///
    /// - Parameters:
    ///   - assessment: What working out the risk came to.
    ///   - kind: The kind of pain it is the risk of.
    init(_ assessment: RiskAssessment, of kind: PainKind) {
        switch assessment {
        case .risk(let risk):
            let text = risk.level.title(of: kind)
            self.init(level: risk.level, text: text, accessibilityLabel: "\(text) for the next 24 hours.")
        case .insufficientData(.migraines(let remaining)):
            self.init(text: "Log \(kind.toLog(remaining: remaining)) to see your \(kind.name) risk.")
        case .insufficientData(.migraineHours):
            let hours = BayesianLogisticRegression.minimumHours
            self.init(text: "Your \(kind.name) risk shows once Headfront has \(hours) hours of weather from the days before your \(kind.plural).")
        case .insufficientData(.loggingTooRecent):
            self.init(text: "Your \(kind.name) risk shows a day after you started logging.")
        case .noRecentWeather:
            self.init(text: "Your \(kind.name) risk shows once weather data for the last 3 hours is in.")
        case .unavailable:
            self.init(text: "Your \(kind.name) risk couldn't be worked out.")
        }
    }

    /// A line with no level, which VoiceOver says as it reads.
    private init(text: String) {
        self.init(level: nil, text: text, accessibilityLabel: text)
    }

    private init(level: RiskLevel?, text: String, accessibilityLabel: String) {
        self.level = level
        self.text = text
        self.accessibilityLabel = accessibilityLabel
    }
}
