import MigraineLog
import MigrainePrediction
import WatchTransfer

// The iPhone's home screen's words and symbols for a level (HomeFeature's MigraineRiskLabel),
// repeated: that module builds for iOS alone. The person reads the same badge on both.
/// What the watch's screen shows and speaks for the risk the iPhone's report carries: the level in
/// words naming the main kind, "High migraine risk", and its symbol.
struct WatchRiskLabel: Equatable {
    /// The level, which picks the badge's color.
    let level: RiskLevel
    /// The level in words, naming the kind: "High migraine risk", "Low joint pain risk".
    let title: String
    /// The SF Symbol drawn beside the words, whose shape differs by level. It only decorates.
    let symbolName: String
    /// The level as VoiceOver says it: "High migraine risk for the next 24 hours".
    let accessibilityLabel: String

    /// The label for the risk `report` carries, or `nil` when it carries none.
    ///
    /// - Parameter report: The iPhone's newest report.
    init?(_ report: PressureReport) {
        guard let level = report.risk else { return nil }
        self.level = level
        title = "\(level.word) \(report.mainKind.name) risk"
        symbolName = level.symbolName
        accessibilityLabel = "\(title) for the next 24 hours"
    }
}

extension RiskLevel {
    /// The level in one word, as the iPhone's home screen starts its title.
    fileprivate var word: String {
        switch self {
        case .low: "Low"
        case .moderate: "Moderate"
        case .high: "High"
        }
    }

    /// The SF Symbol for the level: a check, a circled mark, a warning sign.
    fileprivate var symbolName: String {
        switch self {
        case .low: "checkmark.circle"
        case .moderate: "exclamationmark.circle"
        case .high: "exclamationmark.triangle.fill"
        }
    }
}
