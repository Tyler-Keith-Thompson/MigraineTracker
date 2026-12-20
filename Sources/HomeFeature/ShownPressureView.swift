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
    @ScaledMetric(relativeTo: .title) private var messageSpacing: CGFloat = 12
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.deviceName) private var deviceName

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
