import SwiftUI

// The complications' type, kept here as the watch screen keeps its own (WatchHomeFeature's
// Fonts.swift): DesignSystem imports UIKit and builds for iOS alone. Rounded and bold like the app's,
// each scaled with Dynamic Type from a text style, and the largest each face has room for.
extension Font {
    /// The circular and corner faces' symbol: the risk's, the trend's arrow or a clock, or the "--" in
    /// its place before any report.
    static let widgetSymbol = Font.system(.title2, design: .rounded, weight: .bold)
    /// The trend on the rectangular face, its first and largest line.
    static let widgetTrend = Font.system(.headline, design: .rounded, weight: .bold)
    /// The risk and the age on the rectangular face.
    static let widgetWords = Font.system(.body, design: .rounded, weight: .semibold)
    /// The words under the circular face's symbol, which name it: "High risk", "Pressure", "4h".
    static let widgetCaption = Font.system(.caption, design: .rounded, weight: .bold)
}

extension DynamicTypeSize {
    // The largest size at which the rectangular face, the fullest, still holds its three lines; above
    // it they would be cut off (PressureWidgetSnapshotTests draws each face at its largest size).
    /// The largest text size the faces draw at: larger sizes draw at this one.
    static let largestFace = DynamicTypeSize.xxLarge
}

// DesignSystem's front, amber and signal at their dark values, copied for the same reason as the
// type: a watch face is always dark. A face drawn in the system's tinted mode takes its tint instead,
// and the arrow's shape and the words still say what the color does.
extension Color {
    /// DesignSystem's front blue: a rising or steady trend, a low risk.
    static let widgetFront = Color(red: 0x7F / 255, green: 0xB2 / 255, blue: 0xF0 / 255)
    /// DesignSystem's amber: a falling trend, a moderate risk.
    static let widgetAmber = Color(red: 0xF2 / 255, green: 0xC1 / 255, blue: 0x4E / 255)
    /// DesignSystem's signal red: a fast fall, a high risk.
    static let widgetSignal = Color(red: 0xF0 / 255, green: 0x95 / 255, blue: 0x7F / 255)
}

extension PressureWidgetLabel.Tone {
    /// The color of the trend's arrow or the risk's symbol.
    var color: Color {
        switch self {
        case .calm: .widgetFront
        case .notable: .widgetAmber
        case .strong: .widgetSignal
        }
    }
}

// The few gaps the faces take, named as DesignSystem's Spacing names them: that module builds for
// iOS alone.
enum WidgetSpacing {
    /// Between the parts of one item, such as an arrow and its words.
    static let withinItem: CGFloat = 3
}
