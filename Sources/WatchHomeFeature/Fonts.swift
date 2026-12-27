import MigrainePrediction
import PressureTrend
import SwiftUI

// DesignSystem's type, colors and gaps, copied: that module imports UIKit and is in IOS_MODULES, so
// it builds for iOS alone. A few lines duplicated cost less than a watch build of it for now.
extension Font {
    /// The pressure: scaled with Dynamic Type from the large title style, the largest that fits a
    /// watch's screen beside its arrow.
    static let watchFigure = Font.system(.largeTitle, design: .rounded, weight: .bold)
    /// A button's label, and the trend's arrow beside the figure: scaled with Dynamic Type from the
    /// title 3 style.
    static let watchAction = Font.system(.title3, design: .rounded, weight: .bold)
    /// What the screen says after a tap, and the risk: scaled with Dynamic Type from the headline
    /// style.
    static let watchWords = Font.system(.headline, design: .rounded)
    /// The lines under the figure: the change, where it came from and when, the watch's own reading.
    /// Scaled with Dynamic Type from the footnote style.
    static let watchNote = Font.system(.footnote, design: .rounded)
}

extension Color {
    /// The log button's fill: a blue deep enough to carry white words, as the watch is always dark.
    static let watchAction = Color(red: 0x1F / 255, green: 0x6F / 255, blue: 0xDB / 255)
    /// DesignSystem's front blue at its dark value: a rising or steady trend, a low risk.
    static let watchFront = Color(red: 0x7F / 255, green: 0xB2 / 255, blue: 0xF0 / 255)
    /// DesignSystem's amber at its dark value: a falling trend, a moderate risk.
    static let watchAmber = Color(red: 0xF2 / 255, green: 0xC1 / 255, blue: 0x4E / 255)
    /// DesignSystem's signal red at its dark value: a fast fall, a high risk.
    static let watchSignal = Color(red: 0xF0 / 255, green: 0x95 / 255, blue: 0x7F / 255)
}

extension PressureTendency.Trend {
    /// The arrow's color: the front blue rising or steady, amber falling, the signal red falling fast.
    var color: Color {
        switch self {
        case .rising, .steady, .unknown: .watchFront
        case .falling: .watchAmber
        case .fallingFast: .watchSignal
        }
    }
}

extension RiskLevel {
    /// The symbol's and badge's color: the front blue low, amber moderate, the signal red high.
    var color: Color {
        switch self {
        case .low: .watchFront
        case .moderate: .watchAmber
        case .high: .watchSignal
        }
    }
}

/// The gaps the watch's screen is laid out with, named as DesignSystem's Spacing names them.
enum WatchSpacing {
    /// Between the parts of one item, such as an arrow and its figure.
    static let withinItem: CGFloat = 2
    /// Between the items of the screen.
    static let betweenItems: CGFloat = 8
    /// Between groups of items, such as the legend's.
    static let betweenGroups: CGFloat = 16
}
