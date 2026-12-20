import PressureUnits
import SwiftUI

/// The pressure Home shows: the weather's figure, with the barometer's or the line saying why it's
/// missing under it, or the barometer's figure alone, in the person's unit and the screen's locale,
/// calendar and time zone.
struct ShownPressureView: View {
    let shown: ShownPressure
    let unit: PressureUnit
    @ScaledMetric(relativeTo: .title) private var messageSpacing: CGFloat = 12
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        switch shown {
        case .weather(let weather, barometer: nil):
            PressureReadingView(label: PressureReadingLabel(weather, in: unit, locale: locale, calendar: calendar, timeZone: timeZone))
        case .weather(let weather, barometer: let barometer?):
            VStack(spacing: messageSpacing) {
                PressureReadingView(label: PressureReadingLabel(weather, in: unit, locale: locale, calendar: calendar, timeZone: timeZone))
                LocalPressureView(label: LocalPressureLabel(barometer, in: unit, locale: locale))
            }
        case .weatherWithMotionAccessOff(let weather):
            VStack(spacing: messageSpacing) {
                PressureReadingView(label: PressureReadingLabel(weather, in: unit, locale: locale, calendar: calendar, timeZone: timeZone))
                LocalPressureView(label: .motionAccessOff)
            }
        case .barometer(let barometer):
            PressureReadingView(label: PressureReadingLabel(barometer, in: unit, locale: locale, calendar: calendar, timeZone: timeZone))
        }
    }
}
