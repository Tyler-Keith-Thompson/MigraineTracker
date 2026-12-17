import SwiftUI

// DesignSystem's type and action color, copied: that module imports UIKit and is in IOS_MODULES, so
// it builds for iOS alone. A few lines duplicated cost less than a watch build of it for now.
extension Font {
    /// The app's name, as DesignSystem's `title2Bold`: scaled with Dynamic Type from the title 2 style.
    static let watchTitle = Font.system(.title2, design: .rounded, weight: .bold)
    /// The pressure, as DesignSystem's `largeTitleBold`: scaled with Dynamic Type from the large
    /// title style, the largest that fits a watch's screen.
    static let watchFigure = Font.system(.largeTitle, design: .rounded, weight: .bold)
    /// A button's label and the trend, as DesignSystem's `titleBold` one step smaller for the watch's
    /// width.
    static let watchAction = Font.system(.title3, design: .rounded, weight: .bold)
    /// What the screen says after a tap, and the lines under the figure: scaled with Dynamic Type
    /// from the headline style.
    static let watchWords = Font.system(.headline, design: .rounded)
}

extension Color {
    /// The log button's fill, DesignSystem's `actionPrimary` in dark mode, which the watch always is.
    static let watchAction = Color(red: 0x1F / 255, green: 0x6F / 255, blue: 0xDB / 255)
}
