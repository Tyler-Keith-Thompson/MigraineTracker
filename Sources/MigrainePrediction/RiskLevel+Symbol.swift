// Beside the level rather than in RiskWords, which the watch's modules don't link, so the iPhone's
// screens, the watch's, its complications and the legend that explains them all draw one symbol for it.
// Names alone, so the module stays free of SwiftUI; each screen colors them with its own palette.
extension RiskLevel {
    // A shape for each level, so they differ by more than their words: a check for low, a circled
    // mark for moderate, and a filled warning sign for high. Never an arrow, which is the pressure's
    // (PressureTrend).
    /// The SF Symbol drawn for this level.
    package var symbolName: String {
        switch self {
        case .low: "checkmark.circle"
        case .moderate: "exclamationmark.circle"
        case .high: "exclamationmark.triangle.fill"
        }
    }

    /// The level in one word, which every title of a risk starts with: "High".
    package var word: String {
        switch self {
        case .low: "Low"
        case .moderate: "Moderate"
        case .high: "High"
        }
    }
}
