import BarometerService
import Foundation
import PressureTrend
import PressureUnits

// Written for the ear, so apart from the home screen's labels (PressureTendencyLabel,
// PressureOutlookLabel): those say "-1.5 hPa in 3 h" beside an arrow, which spoken alone leaves out the
// direction. The two share the rounding and the unit's words, through PressureUnits.
/// The sentences Siri says about the pressure, in the person's unit.
struct PressureWords {
    /// What Siri says when the history can't be read.
    static let unreadable = "Headfront can't read its pressure history right now. If your device has just restarted, unlock it once and ask again."

    // The watch's own limit for calling the weather old (PressureReport.staleAge).
    /// How old a reading may be before the answer gives its age: three hours.
    static let staleAge: TimeInterval = 3 * 60 * 60

    /// The unit pressures are said in.
    let unit: PressureUnit
    /// The language and region numbers and times are written for.
    let locale: Locale
    /// The calendar and time zone days and times are told in.
    let calendar: Calendar

    /// Whether `reading` is old enough at `now` for the answer to give its age.
    func isOld(_ reading: PressureReading, now: Date) -> Bool {
        now.timeIntervalSince(reading.timestamp) > Self.staleAge
    }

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
        let isOld = isOld(latest, now: now)
        let pressure = "The pressure \(isOld ? "was" : "is") \(spoken(latest.pressure))"
        let sentences = [
            isOld ? "The newest weather is \(age(of: latest, now: now)) old." : nil,
            trend(tendency).map { "\(pressure) and \($0)." }
                ?? "\(pressure). There isn't enough weather from the 3 hours before it to tell the trend.",
            outlook.map { "The forecast has it \(day(ahead: $0, now: now))." }
        ]
        return sentences.compactMap(\.self).joined(separator: " ")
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
        let reading = "The barometer read \(spoken(barometer.pressure)) \(when)."
        return ["There's no weather from the last day yet.", location, reading].compactMap(\.self).joined(separator: " ")
    }

    private func spoken(_ pressure: Measurement<UnitPressure>) -> String {
        pressure.formatted(.pressure(in: unit).locale(locale)).spoken
    }

    /// The trend and the change, or `nil` when the readings can't tell: "falling fast, down 2.4
    /// hectopascals in 3 hours".
    private func trend(_ tendency: PressureTendency) -> String? {
        guard let change = tendency.threeHourChange else { return nil }
        let rounded = unit.roundedChange(change).value
        let moved = rounded == 0 ? "with no change" : "\(rounded < 0 ? "down" : "up") \(size(change))"
        return trendName(tendency.trend).map { "\($0), \(moved) in 3 hours" }
    }

    private func trendName(_ trend: PressureTendency.Trend) -> String? {
        switch trend {
        case .rising: "rising"
        case .steady: "steady"
        case .falling: "falling"
        case .fallingFast: "falling fast"
        case .unknown: nil
        }
    }

    /// The forecast's day ahead: "falling 6.8 hectopascals by 6:00 PM tomorrow".
    private func day(ahead outlook: PressureOutlook, now: Date) -> String {
        switch outlook {
        case .steady: "steady for the next day"
        case .rising(let change): "rising \(size(change.size)) by \(when(change.time, now: now))"
        case .falling(let change): "falling \(size(change.size)) by \(when(change.time, now: now))"
        }
    }

    /// How far `change` goes, without its sign: "0.05 inches of mercury".
    private func size(_ change: Measurement<UnitPressure>) -> String {
        let rounded = unit.roundedChange(change)
        let number = FloatingPointFormatStyle<Double>.number
            .grouping(.never)
            .precision(.fractionLength(unit.changeFractionLength))
            .locale(locale)
        return Measurement(value: abs(rounded.value), unit: rounded.unit)
            .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: number).locale(locale))
    }

    // The outlook's hours are after now and at most a day after it, so each is today or tomorrow.
    /// `time` as Siri says it: "6:00 PM today" or "6:00 PM tomorrow".
    private func when(_ time: Date, now: Date) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        return "\(time.formatted(style)) \(calendar.isDate(time, inSameDayAs: now) ? "today" : "tomorrow")"
    }

    // Only ever said of a reading past `staleAge`, so never "1 hours".
    /// The whole hours since `reading`: "5 hours".
    private func age(of reading: PressureReading, now: Date) -> String {
        "\(Int(now.timeIntervalSince(reading.timestamp) / 3_600)) hours"
    }
}
