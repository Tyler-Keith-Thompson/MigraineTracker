import Foundation
import MigrainePrediction
import MigraineLog
import PressureUnits

// The level first and the match under it: the model's risk is the answer, and the match, which
// episodes the weather around now looks like, is the reason a person can check against their own
// days. Rejected: the match in the title's place, which would let a few episodes' resemblance speak
// louder than the model fitted to every hour.
/// What the app shows and speaks for the risk of the person's main kind of pain: the level in
/// words, then how the weather around now compares with their episodes' and how sure the risk is,
/// and all of it as one sentence for VoiceOver; or, before there is a risk, what it waits for. Each
/// names the kind: "High migraine risk", "High joint pain risk".
public struct MigraineRiskLabel: Equatable {
    /// The level of the risk, or `nil` when there's no level to show.
    public let level: RiskLevel?

    /// The SF Symbol drawn beside the level, or `nil` when there's no level to show. It only
    /// decorates: the words say the same.
    public var symbolName: String? { level?.symbolName }
    /// The level in words, "High migraine risk", or what the section is when there's none.
    public let title: String
    /// The line under the title at a glance: how the weather compares with the episodes' in a few
    /// words, or why there's no risk to show.
    public let summary: [String]
    /// The lines the screen's details hold: the span the risk is for, how the weather compares with
    /// the episodes' in full and how sure the risk is; none when there's no risk to show.
    public let details: [String]
    /// The title and the details as one sentence for VoiceOver.
    public let accessibilityLabel: String

    /// The label for the risk of `kind`, its pressures in `unit`, written for `locale`.
    ///
    /// - Parameters:
    ///   - risk: The risk to describe.
    ///   - kind: The kind of pain it is the risk of.
    ///   - unit: The unit pressures show in.
    ///   - locale: The language and region the numbers are written for.
    public init(_ risk: MigraineRisk, of kind: PainKind, unit: PressureUnit, locale: Locale) {
        let title = risk.level.title(of: kind)
        let match = MigraineMatchSentence(risk.match, of: kind, unit: unit, locale: locale)
        let certainty = Self.certainty(risk.certainty, from: risk.migrainesLogged, of: kind)
        level = risk.level
        self.title = title
        summary = [match.summary]
        details = [Self.span, match.text, certainty]
        accessibilityLabel = "\(title) for the next 24 hours. \(match.accessibilityText) \(certainty)"
    }

    // The insights' words for how sure a pattern is (InsightsCopy), so the person reads one scale
    // across the app, with the count the risk was learned from.
    /// How sure a risk of `certainty` learned from `count` entries of `kind` is: "How sure: too early
    /// to tell; 2 migraines are not a pattern yet.", "How sure: early sign, from 6 migraines."
    static func certainty(_ certainty: RiskCertainty, from count: Int, of kind: PainKind) -> String {
        switch certainty {
        case .tooEarlyToTell where count == 1: "How sure: too early to tell; \(kind.counted(1)) is not a pattern."
        case .tooEarlyToTell: "How sure: too early to tell; \(kind.counted(count)) are not a pattern yet."
        case .earlySign: "How sure: early sign, from \(kind.counted(count))."
        case .someEvidence: "How sure: some evidence, from \(kind.counted(count))."
        case .strongPattern: "How sure: strong pattern, from \(kind.counted(count))."
        }
    }

    // Before the model fits there is no risk at all, and the words say plainly, in the title's large
    // type, what the person can do to get one: log their first, or how many more to log. The rarer
    // waits, for the history's hours before them or for a day since logging began, go under the
    // section's name, like the other waits.
    /// The label while no model of `kind` can be fitted for want of `missing`.
    ///
    /// - Parameters:
    ///   - missing: What the history lacks.
    ///   - kind: The kind of pain the model is of.
    public init(_ missing: InsufficientData, of kind: PainKind) {
        switch missing {
        case .migraines(let remaining):
            let sentence = "Log \(kind.toLog(remaining: remaining)) and Headfront will start estimating your risk."
            self.init(level: nil, title: sentence, summary: [], accessibilityLabel: sentence)
        case .migraineHours:
            let hours = BayesianLogisticRegression.minimumHours
            let detail = "Headfront will start estimating your risk once it has \(hours) hours of weather "
                + "from the days before your \(kind.plural)."
            self.init(level: nil, title: "\(kind.title) risk", summary: [detail], accessibilityLabel: "\(kind.title) risk. \(detail)")
        case .loggingTooRecent:
            let detail = "Headfront will start estimating your risk a day after you started logging."
            self.init(level: nil, title: "\(kind.title) risk", summary: [detail], accessibilityLabel: "\(kind.title) risk. \(detail)")
        }
    }

    // The words say what the risk waits for rather than that something is wrong.
    /// The label when the history holds no weather reading recent enough to tell the risk of `kind`
    /// from.
    ///
    /// - Parameter kind: The kind of pain it is the risk of.
    public static func noRecentWeather(of kind: PainKind) -> MigraineRiskLabel {
        let detail = "It shows once weather data for the last 3 hours is in."
        return MigraineRiskLabel(level: nil, title: "\(kind.title) risk", summary: [detail], accessibilityLabel: "\(kind.title) risk. \(detail)")
    }

    /// The label when the history or the log couldn't be read for the risk of `kind`.
    ///
    /// - Parameter kind: The kind of pain it is the risk of.
    public static func unavailable(of kind: PainKind) -> MigraineRiskLabel {
        let detail = "The risk couldn't be worked out. It tries again when new weather data comes in."
        return MigraineRiskLabel(level: nil, title: "\(kind.title) risk", summary: [detail], accessibilityLabel: "\(kind.title) risk. \(detail)")
    }

    /// The label of `assessment`, the risk of `kind`, its pressures in `unit`, written for `locale`.
    ///
    /// - Parameters:
    ///   - assessment: What working out the risk came to.
    ///   - kind: The kind of pain it is the risk of.
    ///   - unit: The unit pressures show in.
    ///   - locale: The language and region the numbers are written for.
    public init(_ assessment: RiskAssessment, of kind: PainKind, unit: PressureUnit, locale: Locale) {
        switch assessment {
        case .risk(let risk): self.init(risk, of: kind, unit: unit, locale: locale)
        case .insufficientData(let missing): self.init(missing, of: kind)
        case .noRecentWeather: self = .noRecentWeather(of: kind)
        case .unavailable: self = .unavailable(of: kind)
        }
    }

    // A label with no risk tells what it waits for at a glance, and its details hold nothing more.
    private init(level: RiskLevel?, title: String, summary: [String], accessibilityLabel: String) {
        self.level = level
        self.title = title
        self.summary = summary
        details = []
        self.accessibilityLabel = accessibilityLabel
    }

    /// The span every risk is for.
    private static let span = "For the next 24 hours."
}

extension PainKind {
    /// The entries of the kind still to log, after "Log": "your first migraine" when none is logged
    /// yet, "3 more migraines" otherwise.
    package func toLog(remaining: Int) -> String {
        remaining == MigrainePredictor.migrainesNeeded ? "your \(first)" : counted(more: remaining)
    }
}

extension RiskLevel {
    // A shape for each level, so they differ by more than their words: a check for low, a circled
    // mark for moderate, and a filled warning sign for high.
    /// The SF Symbol drawn for this level.
    package var symbolName: String {
        switch self {
        case .low: "checkmark.circle"
        case .moderate: "exclamationmark.circle"
        case .high: "exclamationmark.triangle.fill"
        }
    }

    /// The level of the risk of `kind` in words: "High migraine risk", "Low joint pain risk".
    package func title(of kind: PainKind) -> String {
        switch self {
        case .low: "Low \(kind.name) risk"
        case .moderate: "Moderate \(kind.name) risk"
        case .high: "High \(kind.name) risk"
        }
    }
}
