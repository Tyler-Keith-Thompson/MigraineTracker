// Every word the insights screen shows, in one place to read and edit. A pattern is said to have
// "come before" an episode, never to have caused or set it off: a case-crossover shows what tends to
// come first, not why, and the note under the title says so.

import Foundation
import InsightsModule
import MigraineLog
import PressureUnits

/// The words of the insights screen.
enum InsightsCopy {
    static let title = "Insights"

    static let note = "These are patterns, not causes. With few episodes, some can be chance. This isn't medical advice: share it with your doctor."

    static let loading = "Looking for patterns…"

    static let failed = "Your insights can't be shown right now. Try again later."

    static let notedHeading = "What you noted"

    static let allKinds = "All kinds"

    static let allKindsHint = "Shows what came before every kind of pain you logged"

    /// The hint of the button that shows `kind` alone.
    static func onlyHint(_ kind: PainKind) -> String {
        "Shows what came before your \(kind.plural) alone"
    }

    /// What the screen says until `kind` has enough episodes: "Log 3 more migraines and Headfront
    /// will start looking for patterns."
    static func needsMore(_ count: Int, of kind: PainKind) -> String {
        "Log \(kind.counted(more: count)) and Headfront will start looking for patterns."
    }

    /// How many events were checked and how many stood out: "Checked 19 things; 2 stood out."
    static func checked(_ count: Int, standingOut: Int, kind: PainKind) -> String {
        guard count > 0 else {
            return "Nothing to compare yet: Headfront has no weather from around your \(kind.plural)."
        }
        let things = count == 1 ? "1 thing" : "\(count) things"
        let outcome = standingOut == 0 ? "none stood out yet" : "\(standingOut) stood out"
        return "Checked \(things); \(outcome)."
    }

    /// How sure a pattern is: "How sure: early sign".
    static func certainty(_ certainty: Certainty) -> String {
        switch certainty {
        case .earlySign: "How sure: early sign"
        case .someEvidence: "How sure: some evidence"
        case .strongPattern: "How sure: strong pattern"
        }
    }

    /// One pattern in one sentence: "Your migraines started more often after the pressure fell
    /// 0.18 inHg or more over a day: 7 of your 10, against 2 in 10 of your ordinary days."
    ///
    /// - Parameters:
    ///   - pattern: The pattern.
    ///   - kind: The kind of pain whose episodes it came before.
    ///   - episodes: How many episodes of the kind are logged.
    ///   - units: The units the person reads pressures and temperatures in.
    static func sentence(for pattern: Pattern, kind: PainKind, episodes: Int, units: InsightUnits) -> String {
        "Your \(kind.plural) started more often \(event(pattern.exposure, units: units)): "
            + "\(episodeCount(pattern, of: episodes)), against \(controlRate(pattern)) of your ordinary days."
    }

    /// One trigger noted: "Before 6 of your 10 migraines, you noted poor sleep."
    static func noted(_ count: TriggerCount, of episodes: Int, kind: PainKind) -> String {
        let name = switch count.trigger {
        case .listed(let trigger): trigger.name
        case .named(let name): name.description
        }
        guard episodes > 1 else {
            return "Before your \(kind.name), you noted \(name)."
        }
        return "Before \(count.episodes) of your \(kind.counted(episodes)), you noted \(name)."
    }

    /// The event, as the rest of the pattern's sentence reads it: "after the pressure fell 6 hPa or
    /// more over a day".
    static func event(_ exposure: Exposure, units: InsightUnits) -> String {
        // One switch for each source, so no one switch grows past what a reader takes in at once.
        let threshold = exposure.threshold ?? 0
        return switch exposure.source {
        case .weather, .barometer: pressureEvent(exposure, threshold: threshold, units: units)
            ?? weatherEvent(exposure, threshold: threshold, units: units)
        case .airQuality: airEvent(exposure, threshold: threshold, units: units)
        case .location, .calendar, .holidays: contextEvent(exposure, threshold: threshold, units: units)
        }
    }

    // Each switch below meets only the events of its own source, so a default that writes nothing
    // runs only where the switch before it has words.
    /// A change in pressure, or `nil` for any other event.
    private static func pressureEvent(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String? {
        switch exposure {
        case .weatherPressureFellOverDay: "after the pressure fell \(units.pressure(threshold)) or more over a day"
        case .weatherPressureRoseOverDay: "after the pressure rose \(units.pressure(threshold)) or more over a day"
        case .weatherPressureFellFast: "after the pressure fell \(units.pressure(threshold)) or more in 3 hours"
        case .barometerPressureFellFast: "after your phone's barometer fell \(units.pressure(threshold)) or more in 3 hours"
        case .barometerPressureRoseFast: "after your phone's barometer rose \(units.pressure(threshold)) or more in 3 hours"
        default: nil
        }
    }

    /// A change in the weather's other conditions.
    private static func weatherEvent(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String {
        switch exposure {
        case .temperatureRoseOverDay: "after the temperature rose \(units.temperatureChange(threshold)) or more over a day"
        case .temperatureFellOverDay: "after the temperature fell \(units.temperatureChange(threshold)) or more over a day"
        case .humidityRoseOverDay: "after the humidity rose \(units.number(threshold)) points or more over a day"
        case .gustsPickedUp: "after the wind's gusts picked up by \(units.speed(threshold)) or more over 12 hours"
        case .wetDay: "after \(units.rain(threshold)) or more of rain or snow over a day"
        default: ""
        }
    }

    /// The air.
    private static func airEvent(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String {
        switch exposure {
        case .unhealthyAir: "when the air quality index was \(units.number(threshold)) or more"
        case .fineParticles: "when fine particles (PM2.5) were at \(units.number(threshold)) µg/m³ or more"
        case .ozone: "when ozone was at \(units.number(threshold)) µg/m³ or more"
        case .pollen: "when pollen was at \(units.number(threshold)) grains per cubic meter or more"
        default: ""
        }
    }

    /// Travel, the calendar and the holidays.
    private static func contextEvent(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String {
        switch exposure {
        case .timeZoneShift: "after travel moved your time zone by \(units.number(threshold)) hours or more over 3 days"
        case .elevationChange: "after you went up or down \(units.height(threshold)) or more in a day"
        case .busyDay: "on days with \(units.number(threshold)) hours or more booked in your calendar"
        case .dayBeforeBusyDay: "the day before \(units.number(threshold)) hours or more booked in your calendar"
        case .publicHoliday: "on public holidays"
        default: ""
        }
    }

    /// How many episodes the event came before, of how many with data: "7 of your 10", "3 of the 5
    /// your phone measured", or "4 of the 8 with data".
    private static func episodeCount(_ pattern: Pattern, of episodes: Int) -> String {
        if pattern.exposure.source == .barometer {
            return "\(pattern.exposedEpisodes) of the \(pattern.episodesWithData) your phone measured"
        }
        if pattern.episodesWithData == episodes {
            return "\(pattern.exposedEpisodes) of your \(pattern.episodesWithData)"
        }
        return "\(pattern.exposedEpisodes) of the \(pattern.episodesWithData) with data"
    }

    // In tenths, a share a person pictures more easily than a percentage of a few dozen hours.
    /// How often the event came before ordinary hours: "2 in 10", "fewer than 1 in 10", or "none".
    private static func controlRate(_ pattern: Pattern) -> String {
        guard pattern.exposedControls > 0, pattern.controlsWithData > 0 else { return "none" }
        let tenths = Int((Double(pattern.exposedControls) / Double(pattern.controlsWithData) * 10).rounded())
        return tenths == 0 ? "fewer than 1 in 10" : "\(tenths) in 10"
    }
}
