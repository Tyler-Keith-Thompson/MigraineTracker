import SwiftUI
import UIKit

// "The instrument": Headfront reads like a well-made weather instrument read at night, calm and exact.
// Ink on a cool off-white surface by day and pale ink on deep navy by night; one blue, front, for
// everything the person acts on or follows (actions, the pressure line, what is chosen); a brick red,
// signal, for pain and high risk, and an amber for moderate risk, each used sparingly so neither
// alarms. ColorTokenTests works out the WCAG contrast of every pairing a screen draws from these hex
// values: text 4.5:1 and more, graphics 3:1 and more.
/// A color of the design system: its sRGB value in light mode and in dark mode, as `0xRRGGBB`.
package struct ColorToken: Sendable, Hashable {
    /// The color in light mode.
    package let light: UInt32
    /// The color in dark mode.
    package let dark: UInt32
}

extension ColorToken {
    /// Text that carries a screen's content.
    package static let ink = ColorToken(light: 0x1B2230, dark: 0xE6E9EF)
    /// Text that labels or explains the content: a unit, a time, a hint.
    package static let inkMuted = ColorToken(light: 0x556072, dark: 0xA3ACBB)
    /// A screen's background.
    package static let surface = ColorToken(light: 0xF6F7F9, dark: 0x0F1622)
    /// The background of a card, raised off the surface.
    package static let raised = ColorToken(light: 0xFFFFFF, dark: 0x182131)
    /// The border of a card in dark mode, where the raised color alone barely parts it from the
    /// surface.
    package static let hairline = ColorToken(light: 0xDDE1E7, dark: 0x2A3547)
    /// What the person acts on or follows: a button, the pressure's line, the thing chosen.
    package static let front = ColorToken(light: 0x1F5FA8, dark: 0x7FB2F0)
    /// Text and icons drawn on a fill of ``front``.
    package static let onFront = ColorToken(light: 0xFFFFFF, dark: 0x0F1622)
    /// A faint fill of ``front`` behind what is chosen, and behind a low risk.
    package static let frontTint = ColorToken(light: 0xE3ECF7, dark: 0x1B2E49)
    /// Pain, a high risk, and an action that deletes what the person recorded.
    package static let signal = ColorToken(light: 0xA63A28, dark: 0xF0957F)
    /// A faint fill of ``signal`` behind a high risk.
    package static let signalTint = ColorToken(light: 0xF8E4E0, dark: 0x33201F)
    /// A moderate risk.
    package static let amber = ColorToken(light: 0x8A5A00, dark: 0xF2C14E)
    /// A faint fill of ``amber`` behind a moderate risk.
    package static let amberTint = ColorToken(light: 0xF8EDD6, dark: 0x2E2914)
    /// The span of a chart that holds a forecast.
    package static let chartForecastSpan = ColorToken(light: 0xE6EAF0, dark: 0x1C2638)
    /// The barometer on a chart of several series.
    package static let chartBarometer = ColorToken(light: 0x4A5568, dark: 0xD5DCE8)
    /// The temperature on a chart of several series.
    package static let chartTemperature = ColorToken(light: 0xA87B00, dark: 0xA98A30)
    /// The relative humidity on a chart of several series.
    package static let chartHumidity = ColorToken(light: 0x0092A0, dark: 0x4BE8E8)
    /// The air quality on a chart of several series.
    package static let chartAirQuality = ColorToken(light: 0x4F6B00, dark: 0x9AE06E)
    /// Sleep on a chart of several series.
    package static let chartSleep = ColorToken(light: 0x8A6FE0, dark: 0x7E6BE0)
    /// Heart rate variability on a chart of several series.
    package static let chartHeartRateVariability = ColorToken(light: 0xD6336F, dark: 0xC75B85)
    /// A mark on a chart that stands for a headache.
    package static let chartMarkerHeadache = ColorToken(light: 0x6A1B9A, dark: 0xCE93D8)
    /// A mark on a chart that stands for joint pain.
    package static let chartMarkerJointPain = ColorToken(light: 0x00695C, dark: 0x4DB6AC)
    /// A mark on a chart that stands for back pain.
    package static let chartMarkerBackPain = ColorToken(light: 0xA64B00, dark: 0xFFB74D)
    /// A mark on a chart that stands for a kind of pain the person named.
    package static let chartMarkerOther = ColorToken(light: 0x6D4C41, dark: 0xBCAAA4)
}

extension Color {
    /// Text that carries a screen's content.
    public static let ink = Color(.ink)
    /// Text that labels or explains the content: a unit, a time, a hint.
    public static let inkMuted = Color(.inkMuted)
    /// A screen's background.
    public static let surface = Color(.surface)
    /// The background of a card, raised off the surface.
    public static let raised = Color(.raised)
    /// The border of a card in dark mode.
    public static let hairline = Color(.hairline)
    /// What the person acts on or follows: a button's fill or outline, a chart's line and bars, the
    /// control that is chosen.
    public static let front = Color(.front)
    /// Text and icons on a fill of ``front``, such as the label of the main button.
    public static let onFront = Color(.onFront)
    /// A faint fill of ``front``: behind the control that is chosen, so it stands out by more than
    /// its color, and behind a low risk.
    public static let frontTint = Color(.frontTint)
    /// Pain on a chart, a high risk, and the text and outline of an action that deletes something the
    /// person recorded.
    public static let signal = Color(.signal)
    /// A faint fill of ``signal`` behind a high risk.
    public static let signalTint = Color(.signalTint)
    /// A moderate risk.
    public static let amber = Color(.amber)
    /// A faint fill of ``amber`` behind a moderate risk.
    public static let amberTint = Color(.amberTint)

    // A dynamic UIColor resolves against each trait collection, so one token follows light and
    // dark mode wherever it is drawn.
    fileprivate init(_ token: ColorToken) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: token.dark) : UIColor(hex: token.light) })
    }
}

extension Color {
    // A faint shade behind the part of a chart still to come, under the line and the muted text, so
    // the forecast reads apart from what was recorded by more than its dashes.
    /// The span of a chart that holds a forecast.
    public static let chartForecastSpan = Color(.chartForecastSpan)
}

// A color for each series drawn over the pressure's front blue on one plot. They part from each other and
// from the pain marks by lightness as well as hue, so the pairs a color-blind person confuses still
// differ, and each series carries a symbol too. Each passes 3:1 as a graphic on the surface and on the
// forecast's span (ColorTokenTests); none is for text.
extension Color {
    // A gray, as it is the pressure again, read otherwise.
    /// The barometer on a chart of several series.
    public static let chartBarometer = Color(.chartBarometer)
    /// The temperature on a chart of several series.
    public static let chartTemperature = Color(.chartTemperature)
    /// The relative humidity on a chart of several series.
    public static let chartHumidity = Color(.chartHumidity)
    /// The air quality on a chart of several series.
    public static let chartAirQuality = Color(.chartAirQuality)
    /// Sleep on a chart of several series.
    public static let chartSleep = Color(.chartSleep)
    /// Heart rate variability on a chart of several series.
    public static let chartHeartRateVariability = Color(.chartHeartRateVariability)
}

// A shade for each other kind of pain the history marks, apart from the migraines' signal red, the
// line's blue and each other, and each drawn with a symbol of its own, so a kind reads by more than its
// color. Each passes WCAG AA's 4.5:1 as text on the surface and on a card (ColorTokenTests).
extension Color {
    /// A mark on a chart that stands for a headache.
    public static let chartMarkerHeadache = Color(.chartMarkerHeadache)
    /// A mark on a chart that stands for joint pain.
    public static let chartMarkerJointPain = Color(.chartMarkerJointPain)
    /// A mark on a chart that stands for back pain.
    public static let chartMarkerBackPain = Color(.chartMarkerBackPain)
    /// A mark on a chart that stands for a kind of pain the person named.
    public static let chartMarkerOther = Color(.chartMarkerOther)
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
