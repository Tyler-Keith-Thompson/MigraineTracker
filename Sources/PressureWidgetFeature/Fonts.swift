import SwiftUI

// The complications' type, kept here as the watch screen keeps its own (WatchHomeFeature's
// Fonts.swift): DesignSystem imports UIKit and builds for iOS alone. Rounded and bold like the app's,
// each scaled with Dynamic Type from a text style, and the largest each face has room for.
extension Font {
    /// The symbol in the middle of the circular and corner faces: the trend's arrow, or a clock.
    static let widgetSymbol = Font.system(.title2, design: .rounded, weight: .bold)
    /// The trend on the rectangular face, its first and largest line.
    static let widgetTrend = Font.system(.headline, design: .rounded, weight: .bold)
    /// The risk and the age on the rectangular face.
    static let widgetWords = Font.system(.body, design: .rounded, weight: .semibold)
    /// The short word under the circular face's symbol.
    static let widgetCaption = Font.system(.caption, design: .rounded, weight: .bold)
}

extension DynamicTypeSize {
    // The largest size at which the rectangular face, the fullest, still holds its three lines; above
    // it they would be cut off (PressureWidgetSnapshotTests draws each face at its largest size).
    /// The largest text size the faces draw at: larger sizes draw at this one.
    static let largestFace = DynamicTypeSize.xxLarge
}
