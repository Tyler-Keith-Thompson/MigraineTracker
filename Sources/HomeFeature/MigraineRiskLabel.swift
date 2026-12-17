import Foundation
import MigrainePrediction
import PressureUnits

/// What the home screen shows and speaks for the migraine risk: the level in words, what decided it,
/// and all of it as one sentence for VoiceOver.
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

    /// The label for `risk`, with the general rule's drop written in `unit` for `locale`.
    ///
    /// - Parameters:
    ///   - risk: The risk to describe.
    ///   - unit: The unit the rule's drop is written in.
    ///   - locale: The language and region the numbers are written for.
    init(_ risk: MigraineRisk, in unit: PressureUnit, locale: Locale) {
        let drop = PressureFormatStyle(unit: unit, locale: locale).format(Measurement(value: PressureDropRule.drop, unit: .hectopascals))
        let basis: (shown: String, spoken: String) = switch risk.basis {
        case .pressureDropRule:
            (Self.ruleDetail(risk, drop: "\(drop.digits) \(drop.symbol)"), Self.ruleDetail(risk, drop: drop.spoken))
        case .logisticRegression:
            ("Learned from the \(risk.migrainesLogged) migraines you've logged.", "Learned from the \(risk.migrainesLogged) migraines you've logged.")
        }
        symbolName = risk.level.symbolName
        title = risk.level.title
        details = [Self.span, basis.shown]
        accessibilityLabel = "\(risk.level.title) for the next 24 hours. \(basis.spoken)"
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

    // Until five migraines are logged the rule decides; with five or more it decides only while the
    // history holds too few of the hours before them, so the words say what it waits for in each case.
    /// What the general rule is, with its drop written as `drop`, and why it decides.
    private static func ruleDetail(_ risk: MigraineRisk, drop: String) -> String {
        let rule = "a drop of \(drop) or more in a day means high risk."
        guard risk.migrainesLogged < MigrainePredictor.migrainesNeeded else {
            let hours = LogisticRegression.minimumMigraineHours
            return "A general rule decides until your history holds \(hours) hours of pressure from before your migraines: \(rule)"
        }
        let logged = risk.migrainesLogged == 1 ? "1 migraine" : "\(risk.migrainesLogged) migraines"
        return "A general rule decides until you've logged \(MigrainePredictor.migrainesNeeded) migraines: \(rule) You've logged \(logged)."
    }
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
