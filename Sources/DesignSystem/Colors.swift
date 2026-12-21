import SwiftUI
import UIKit

extension Color {
    /// Text that carries a screen's content.
    public static let textPrimary = Color(light: 0x1D1C1D, dark: 0xD1D2D3)
    /// Text that labels or explains the content: a unit, a time, a hint.
    public static let textSecondary = Color(light: 0x5E5D60, dark: 0xA8A9AC)

    // A dynamic UIColor resolves against each trait collection, so one token follows light and
    // dark mode wherever it is drawn.
    fileprivate init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    fileprivate convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    // White text on either shade passes WCAG AA, 6.8:1 and 4.8:1.
    /// The fill of a screen's main action, such as a prominent button.
    public static let actionPrimary = Color(light: 0x0B57B8, dark: 0x1F6FDB)
}

extension Color {
    // Lighter than the action fill in dark mode, where that blue as text would fall short of AA.
    // On the selected fill it passes WCAG AA, 5.7:1 light and 6.0:1 dark, and more on the screen's
    // own background.
    /// The icon and text of the control that is chosen: the screen showing, the option picked.
    public static let selectedContent = Color(light: 0x0B57B8, dark: 0x6CA8FF)
    /// The fill behind the control that is chosen, so it stands out by more than its color.
    public static let selectedFill = Color(light: 0xE3ECF8, dark: 0x16294A)
}

extension Color {
    // The selected content's shades, which pass WCAG AA as text on the screen's background, 6.8:1
    // light and 8.7:1 dark, where the action fill's dark blue would not.
    /// The text and outline of a lesser action beside a screen's main one, such as Undo.
    public static let actionSecondary = Color(light: 0x0B57B8, dark: 0x6CA8FF)
    // As text on the screen's background, 6.5:1 light and 9.2:1 dark.
    /// The text and outline of an action that deletes something the person recorded.
    public static let actionDestructive = Color(light: 0xB3261E, dark: 0xFF8A80)
}

extension Color {
    // The selected content's shades: as a graphic on the screen's background they pass WCAG's 3:1
    // for non-text contrast, 6.8:1 light and 8.7:1 dark.
    /// The bars of a chart.
    public static let chartBar = Color(light: 0x0B57B8, dark: 0x6CA8FF)
}

extension Color {
    // The bars' shades, so a source's histogram and its line read as one: as a graphic on the
    // screen's background they pass WCAG's 3:1 for non-text contrast, 6.8:1 light and 8.7:1 dark.
    /// The line of a chart.
    public static let chartLine = Color(light: 0x0B57B8, dark: 0x6CA8FF)
    // Red against the line's blue, and drawn dashed, so a marker differs from the line by more than
    // its color. As a graphic on the screen's background it passes WCAG's 3:1, 6.5:1 light and 9.2:1
    // dark.
    /// A mark on a chart that stands for an event, such as a migraine.
    public static let chartMarker = Color(light: 0xB3261E, dark: 0xFF8A80)
}

extension Color {
    // A faint shade behind the part of a chart still to come, under the line and the secondary text,
    // so the forecast reads apart from what was recorded by more than its dashes. The line on it
    // passes WCAG's 3:1 for a graphic, 5.9:1 light and 6.1:1 dark, and the secondary text WCAG AA's
    // 4.5:1, 5.6:1 light and 6.3:1 dark.
    /// The span of a chart that holds a forecast.
    public static let chartForecastSpan = Color(light: 0xEDEEF2, dark: 0x26282D)
}

// A shade for each other kind of pain the history marks, apart from the migraines' red, the line's
// blue and each other, and each drawn with a symbol of its own, so a kind reads by more than its
// color. As a graphic, and as text, on the screen's background each passes WCAG AA's 4.5:1, more
// than the 3:1 a graphic needs: headache 9.4:1 light and 8.8:1 dark, joint pain 6.6:1 and 8.6:1,
// back pain 5.8:1 and 12.1:1, any other kind 7.6:1 and 9.4:1.
extension Color {
    /// A mark on a chart that stands for a headache.
    public static let chartMarkerHeadache = Color(light: 0x6A1B9A, dark: 0xCE93D8)
    /// A mark on a chart that stands for joint pain.
    public static let chartMarkerJointPain = Color(light: 0x00695C, dark: 0x4DB6AC)
    /// A mark on a chart that stands for back pain.
    public static let chartMarkerBackPain = Color(light: 0xA64B00, dark: 0xFFB74D)
    /// A mark on a chart that stands for a kind of pain the person named.
    public static let chartMarkerOther = Color(light: 0x6D4C41, dark: 0xBCAAA4)
}
