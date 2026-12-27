import BarometerService
import Foundation
import IntentSupport
import PressureTrend
import PressureUnits

/// The sentences Siri says about the pressure, in the person's unit: the pressure and its trend
/// (`SpokenPressure`), and what only the iPhone knows, the forecast's day ahead and the barometer.
struct PressureWords {
    /// What Siri says when the history can't be read.
    static let unreadable = "Headfront can't read its pressure history right now. If your device has just restarted, unlock it once and ask again."

    /// The unit pressures are said in.
    let unit: PressureUnit
    /// The language and region numbers and times are written for.
    let locale: Locale
    /// The calendar and time zone days and times are told in.
    let calendar: Calendar

    private var spoken: SpokenPressure { SpokenPressure(unit: unit, locale: locale) }

    /// The answer from the weather: "The pressure is 29.92 inches of mercury and falling, down 0.05
    /// inches of mercury in 3 hours. The forecast has it falling 0.20 inches of mercury by 6:00 PM
    /// tomorrow."
    ///
    /// - Parameters:
    ///   - latest: The newest weather reading.
    ///   - tendency: The trend at that reading.
    ///   - outlook: The forecast's day ahead, or `nil` to leave it out.
    ///   - now: The time now, whose day is "today".
    func sentence(_ latest: PressureReading, tendency: PressureTendency, outlook: PressureOutlook?, now: Date) -> String {
        let pressure = spoken.sentence(latest.pressure, at: latest.timestamp, threeHourChange: tendency.threeHourChange, now: now)
        let forecast = outlook.map { "The forecast has it \(day(ahead: $0, now: now))." }
        return [pressure, forecast].compactMap(\.self).joined(separator: " ")
    }

    // In the past, with its time and never "here": the reading may be hours old, or have come from another
    // of the person's devices.
    /// The answer while there is no weather: the barometer's newest reading and when it was taken, or that
    /// there is none and how to get one.
    ///
    /// - Parameters:
    ///   - barometer: The barometer's newest reading, or `nil` when there is none.
    ///   - needsLocation: Whether the weather is missing because no location is known to ask for it at.
    ///   - now: The time now.
    func sentence(barometer: PressureReading?, needsLocation: Bool, now: Date) -> String {
        guard let barometer else {
            let remedy = needsLocation ? "It doesn't know where you are yet, so it can't get the weather." : "Open it while you're online to get one."
            return "Headfront has no pressure reading from the last day yet. \(remedy)"
        }
        let location = needsLocation ? "Headfront doesn't know where you are yet, so it can't get the weather." : nil
        let when = SpokenTime.phrase(barometer.timestamp, now: now, locale: locale, calendar: calendar)
        let reading = "The barometer read \(spoken.words(barometer.pressure)) \(when)."
        return ["There's no weather from the last day yet.", location, reading].compactMap(\.self).joined(separator: " ")
    }

    /// The forecast's day ahead: "falling 6.8 hectopascals by 6:00 PM tomorrow".
    private func day(ahead outlook: PressureOutlook, now: Date) -> String {
        switch outlook {
        case .steady: "steady for the next day"
        case .rising(let change): "rising \(spoken.size(change.size)) by \(when(change.time, now: now))"
        case .falling(let change): "falling \(spoken.size(change.size)) by \(when(change.time, now: now))"
        }
    }

    // The outlook's hours are after now and at most a day after it, so each is today or tomorrow.
    /// `time` as Siri says it: "6:00 PM today" or "6:00 PM tomorrow".
    private func when(_ time: Date, now: Date) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        return "\(time.formatted(style)) \(calendar.isDate(time, inSameDayAs: now) ? "today" : "tomorrow")"
    }
}
