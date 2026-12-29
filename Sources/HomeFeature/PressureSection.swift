import BarometerService
import DesignSystem
import PressureUnits
import SwiftUI

// The reading first, as the one thing the screen is for, over the faint contours of its day, with
// the day itself as a curve under it; then the trend and the forecast on one line. The barometer's
// reading, which differs from the weather's by the phone's height as much as by the weather, is in
// the screen's details (HomeDetails).
/// Home's pressure: the reading (the weather's figure, or the barometer's alone until the weather
/// gives one) over contours of its day, the curve of its day, or in the place of both the chart of all
/// the weather, and the trend with the forecast's day ahead, in the person's unit and the screen's locale, calendar and time zone.
struct PressureSection: View {
    let shown: ShownPressure
    /// The trend's words.
    let tendency: PressureTendencyLabel
    /// The forecast's day ahead in words, or `nil` while there is none to tell.
    let outlook: PressureOutlookLabel?
    /// The weather's day as a line, or `nil` while there are too few readings to draw one.
    let sparkline: PressureSparkline?
    /// The chart of all the weather, or `nil` while the person doesn't try it here or there is none yet.
    let allWeather: HomeWeatherChart?
    let unit: PressureUnit
    // Given by HomeView rather than read from the environment here: ViewInspector builds a child
    // view outside SwiftUI, where an @Environment property is never installed and holds the host's
    // values only when the library's byte-pattern injection happens to find exactly one match in
    // the struct's bytes; when it doesn't, the property reads the simulator's locale and time zone.
    /// The language and region the numbers and the time are written for.
    let locale: Locale
    /// The calendar the time is written in.
    let calendar: Calendar
    /// The time zone the time is shown in.
    let timeZone: TimeZone
    /// What the words call this device, "iPhone" or "iPad", whose barometer they name.
    let deviceName: String
    @ScaledSpacing(.betweenGroups) private var groupSpacing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledSpacing(.withinItem) private var lineSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: groupSpacing) {
            VStack(alignment: .leading, spacing: lineSpacing) {
                PressureReadingView(label: label(for: main))
                if let sparkline {
                    sparkline.transition(reduceMotion ? .identity : .drawOn)
                }
                allWeather
            }
            .background {
                if let sparkline {
                    IsobarContours(sparkline: sparkline)
                }
            }
            PressureTrendLine(tendency: tendency, outlook: outlook)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.9), value: sparkline != nil)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The reading the large figure shows.
    private var main: PressureReading {
        switch shown {
        case .weather(let weather, barometer: _), .weatherWithMotionAccessOff(let weather): weather
        case .barometer(let barometer): barometer
        }
    }

    private func label(for reading: PressureReading) -> PressureReadingLabel {
        PressureReadingLabel(reading, in: unit, locale: locale, calendar: calendar, timeZone: timeZone, deviceName: deviceName)
    }
}

extension ShownPressure {
    /// The line the screen's details hold about the barometer, or `nil` when the figure is the
    /// barometer's or there is nothing to say of it.
    ///
    /// - Parameters:
    ///   - unit: The unit the pressure is shown in.
    ///   - locale: The language and region the numbers are written for.
    ///   - deviceName: What the words call this device, whose barometer they name.
    func localLabel(in unit: PressureUnit, locale: Locale, deviceName: String) -> LocalPressureLabel? {
        switch self {
        case .weather(_, barometer: let barometer?): LocalPressureLabel(barometer, in: unit, locale: locale, deviceName: deviceName)
        case .weatherWithMotionAccessOff: .motionAccessOff(deviceName: deviceName)
        case .weather(_, barometer: nil), .barometer: nil
        }
    }
}
