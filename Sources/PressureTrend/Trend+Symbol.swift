// Here rather than in each module that draws a trend, so the iPhone's home screen, the watch's screen,
// its complications and the legend that explains them all draw one symbol for it. A name alone, so the
// module stays free of SwiftUI; each screen colors it with its own palette.
extension PressureTendency.Trend {
    // Of the pressure's and the risk's symbols on the app's screens and faces, only the pressure's are
    // arrows. The slope says how fast: a fall slants, a fast fall drops straight down. Rejected: a
    // filled circle around the fast fall's arrow, which looks like the risk's circled symbols, and
    // `arrow.down.to.line`, which reads as the pressure bottoming out.
    /// The SF Symbol drawn for this trend, always an arrow, or `nil` when the trend is unknown.
    package var symbolName: String? {
        switch self {
        case .rising: "arrow.up.right"
        case .steady: "arrow.right"
        case .falling: "arrow.down.right"
        case .fallingFast: "arrow.down"
        case .unknown: nil
        }
    }

    // The complication on one line of text, which the watch curves along some faces' dials: there it
    // leaves out a symbol within the words, and turns one before them with the curve, so a level arrow
    // would point down. A character is drawn where it stands. The variation selector (U+FE0E) keeps the
    // slanted ones from being drawn as emoji.
    /// The arrow ``symbolName`` draws as a character, for a line of plain text, or `nil` when the trend
    /// is unknown.
    package var arrow: String? {
        switch self {
        case .rising: "\u{2197}\u{FE0E}"
        case .steady: "\u{2192}"
        case .falling: "\u{2198}\u{FE0E}"
        case .fallingFast: "\u{2193}"
        case .unknown: nil
        }
    }

    /// The trend in words that name the pressure, as the watch shows and speaks it: "Pressure falling
    /// fast", "No pressure trend yet".
    package var phrase: String {
        switch self {
        case .rising: "Pressure rising"
        case .steady: "Pressure steady"
        case .falling: "Pressure falling"
        case .fallingFast: "Pressure falling fast"
        case .unknown: "No pressure trend yet"
        }
    }
}
