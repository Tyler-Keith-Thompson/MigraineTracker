// The Health lines of an episode's card, under its weather lines: what the person noted, then each
// figure Health recorded before the episode, named by what was measured and beside the person's usual
// where there is one. Health records no stress itself, so nothing here is called a stress level, and
// nothing says what a figure caused or what to do about it.

import Foundation
import InsightsModule
import MigraineLog

extension InsightsCopy {
    /// What VoiceOver says tapping a closed episode's card with Health figures does.
    static let episodeWithHealthOpenHint = "Shows the next day, how rare the change was and what Health recorded before it."
    /// What VoiceOver says tapping an open episode's card with Health figures does.
    static let episodeWithHealthCloseHint = "Hides the next day, how rare the change was and what Health recorded before it."

    /// The line over the Health figures, naming what the person noted: "You noted poor sleep and
    /// stress. Health recorded before it:".
    static func episodeHealthHeading(_ health: EpisodeHealth) -> String {
        "You noted \(health.noted.map(\.name).joined(separator: " and ")). Health recorded before it:"
    }

    /// One line a figure: "Heart rate variability 38 ms; your usual 52 ms", "Sleep 5 h 30 min",
    /// "Bedtime 1 h 10 min later than your usual", each with its name and unit spelled out for
    /// VoiceOver.
    static func healthLines(_ health: EpisodeHealth, units: InsightUnits) -> [CardLine] {
        health.figures.map { healthLine($0, units: units) }
    }

    /// The line of one figure.
    private static func healthLine(_ figure: HealthFigure, units: InsightUnits) -> CardLine {
        switch figure.measure {
        case .heartRateVariability:
            measured("Heart rate variability", figure, as: { units.wholeAmount($0, "ms", spoken: "millisecond", "milliseconds") })
        case .restingHeartRate:
            measured("Resting heart rate", figure, as: { units.wholeAmount($0, "bpm", spoken: "beat a minute", "beats a minute") })
        case .sleep:
            measured("Sleep", figure, as: units.duration)
        case .deepSleep:
            measured("Deep sleep", figure, as: units.duration)
        case .awake:
            measured("Awake in the night", figure, as: units.duration)
        case .bedtime:
            fromUsual("Bedtime", figure.value, units: units)
        case .wakeTime:
            fromUsual("Wake time", figure.value, units: units)
        }
    }

    /// "Sleep 5 h 30 min; your usual 7 h", or without the usual "Sleep 5 h 30 min".
    private static func measured(_ name: String, _ figure: HealthFigure, as amount: (Double) -> CardLine) -> CardLine {
        let value = amount(figure.value)
        guard let usual = figure.usual.map(amount) else {
            return CardLine(text: "\(name) \(value.text)", spoken: "\(name) \(value.spoken)")
        }
        return CardLine(
            text: "\(name) \(value.text); your usual \(usual.text)",
            spoken: "\(name) \(value.spoken); your usual \(usual.spoken)"
        )
    }

    /// "Bedtime 1 h 10 min later than your usual", "Wake time 40 min earlier than your usual",
    /// "Bedtime at your usual time" within half a minute.
    private static func fromUsual(_ name: String, _ hours: Double, units: InsightUnits) -> CardLine {
        let minutes = Int((hours * 60).rounded())
        guard minutes != 0 else {
            return CardLine(text: "\(name) at your usual time", spoken: "\(name) at your usual time")
        }
        let size = units.duration(Double(abs(minutes)) / 60)
        let way = minutes > 0 ? "later" : "earlier"
        return CardLine(
            text: "\(name) \(size.text) \(way) than your usual",
            spoken: "\(name) \(size.spoken) \(way) than your usual"
        )
    }
}

extension InsightUnits {
    /// A whole amount and its unit: "38 ms", spoken "38 milliseconds".
    fileprivate func wholeAmount(_ value: Double, _ symbol: String, spoken one: String, _ many: String) -> CardLine {
        let digits = number(value, fractionLength: 0)
        return CardLine(text: "\(digits)\u{00A0}\(symbol)", spoken: "\(digits) \(digits == "1" ? one : many)")
    }

    /// A span of `hours`, to the minute: "5 h 30 min", "45 min", "7 h", spoken "5 hours 30 minutes".
    fileprivate func duration(_ hours: Double) -> CardLine {
        let minutes = Int((hours * 60).rounded())
        let whole = minutes / 60
        let rest = minutes % 60
        let hourDigits = number(Double(whole), fractionLength: 0)
        let minuteDigits = number(Double(rest), fractionLength: 0)
        let spokenHours = "\(hourDigits) \(whole == 1 ? "hour" : "hours")"
        let spokenMinutes = "\(minuteDigits) \(rest == 1 ? "minute" : "minutes")"
        if whole == 0 {
            return CardLine(text: "\(minuteDigits)\u{00A0}min", spoken: spokenMinutes)
        }
        if rest == 0 {
            return CardLine(text: "\(hourDigits)\u{00A0}h", spoken: spokenHours)
        }
        return CardLine(text: "\(hourDigits)\u{00A0}h \(minuteDigits)\u{00A0}min", spoken: "\(spokenHours) \(spokenMinutes)")
    }
}
