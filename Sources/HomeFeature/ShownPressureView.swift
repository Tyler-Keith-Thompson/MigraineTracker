import BarometerService
import DesignSystem
import PressureUnits
import SwiftUI

/// The pressure Home shows: the weather's figure, with the barometer's or the line saying why it's
/// missing under it, or the barometer's figure alone, in the person's unit and the screen's locale,
/// calendar and time zone.
struct ShownPressureView: View {
    let shown: ShownPressure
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
    @ScaledMetric(relativeTo: .title) private var messageSpacing: CGFloat = 12

    var body: some View {
        switch shown {
        case .weather(let weather, barometer: nil):
            PressureReadingView(label: label(for: weather))
        case .weather(let weather, barometer: let barometer?):
            VStack(spacing: messageSpacing) {
                PressureReadingView(label: label(for: weather))
                LocalPressureView(label: LocalPressureLabel(barometer, in: unit, locale: locale, deviceName: deviceName))
            }
        case .weatherWithMotionAccessOff(let weather):
            VStack(spacing: messageSpacing) {
                PressureReadingView(label: label(for: weather))
                LocalPressureView(label: .motionAccessOff(deviceName: deviceName))
            }
        case .barometer(let barometer):
            PressureReadingView(label: label(for: barometer))
        }
    }

    private func label(for reading: PressureReading) -> PressureReadingLabel {
        PressureReadingLabel(reading, in: unit, locale: locale, calendar: calendar, timeZone: timeZone, deviceName: deviceName)
    }
}
