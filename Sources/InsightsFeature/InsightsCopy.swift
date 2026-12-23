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

    /// The one line under the title, which the method notes say in full.
    static let shortNote = "Patterns, not causes. Not medical advice."

    static let note = "These are patterns, not causes. With few episodes, some can be chance. This isn't medical advice: share it with your doctor."

    /// What the button beside the short note is called to VoiceOver.
    static let methodNotesLabel = "How Headfront finds these"

    // How the counts on the screen are worked out, out of the way until asked for: the patterns'
    // matched weeks, the latest episodes' ordinary days, and the hours a card's changes span.
    /// The notes the button beside the short note shows: the note in full, then how the screen's
    /// comparisons work.
    static let methodNotes = [
        note,
        "Patterns compare each episode's hour with the same hour and weekday 1 to 4 weeks before and after it, leaving out "
            + "weeks within a day of another episode or before you started logging, so an episode counts once the weeks after it are in.",
        "Your latest episodes are compared with your ordinary days in the 90 days before them, leaving out days within a day of another "
            + "episode.",
        windowNote
    ]

    static let loading = "Looking for patterns…"
    static let updating = "Updating…"

    static let failed = "Your insights can't be shown right now. Try again later."

    static let notedHeading = "What you noted"

    /// A closed section's heading with how many it holds: "What you noted (3)".
    static func counted(_ heading: String, _ count: Int) -> String {
        "\(heading) (\(count))"
    }

    /// What VoiceOver says of a section or a card that opens: whether it is open.
    static func openness(_ isOpen: Bool) -> String {
        isOpen ? "Shown" : "Hidden"
    }
    /// The heading over a kind's patterns, or what they wait for.
    static let patternsHeading = "Patterns"

    static let allKinds = "All kinds"

    static let allKindsHint = "Shows what came before every kind of pain you logged"

    /// The hint of the button that shows `kind` alone.
    static func onlyHint(_ kind: PainKind) -> String {
        "Shows what came before your \(kind.plural) alone"
    }

    // Says why logged episodes don't count yet rather than asking for ones already logged: an
    // episode waits for the weeks after it for its controls, one without weather can't be compared,
    // and one too close to others never can. When crowding holds patterns back, logging more of the
    // same won't start them, so the words say what Headfront needs instead of promising they will.
    // Three short lines at most: how the comparison works is in the method notes (methodNotes).
    /// What the screen says until enough of `kind`'s episodes can be compared, in three lines at
    /// most: how many are logged and can be compared, why the others wait or can't be, and when
    /// patterns can start, how many more to log, or what Headfront needs. ["You've logged 6
    /// migraines; 1 can be compared so far.", "4 wait for the weeks after them; 1 has no weather
    /// from when it started.", "Patterns can start on Dec 27."]
    ///
    /// - Parameters:
    ///   - counts: Where the kind's episodes stand.
    ///   - logged: How many episodes of the kind are logged.
    ///   - kind: The kind of pain.
    ///   - units: The units, whose calendar writes the day.
    /// - Returns: The lines, one with nothing logged.
    static func waiting(_ counts: EpisodeCounts, logged: Int, kind: PainKind, units: InsightUnits) -> [String] {
        guard logged > 0 else {
            return ["Log \(kind.counted(Insights.episodesNeeded)) and Headfront will start looking for patterns."]
        }
        let usable = counts.usable > 0 && counts.usable < logged ? "; \(counts.usable) can be compared so far" : ""
        let reasons = waitingReasons(counts, logged: logged)
        let outcome = if let start = counts.patternsStart {
            "Patterns can start on \(units.day(start))."
        } else if counts.crowded > 0 {
            "Patterns need \(kind.counted(more: counts.moreToLog)) with no other \(kind.name) around the same time 1 to 4 weeks before and after."
        } else {
            "Log \(kind.counted(more: counts.moreToLog)) and Headfront will start looking for patterns."
        }
        return ["You've logged \(kind.counted(logged))\(usable)."]
            + (reasons.isEmpty ? [] : [reasons.joined(separator: "; ").capitalizingFirstLetter + "."])
            + [outcome]
    }

    /// Why some of the logged episodes can't be compared yet, a clause each: "4 wait for the weeks
    /// after them", "it has no weather from when it started".
    private static func waitingReasons(_ counts: EpisodeCounts, logged: Int) -> [String] {
        // "It" for the one episode logged, a count otherwise, and the verb agreeing with either.
        func subject(_ count: Int) -> String { logged == 1 ? "it" : "\(count)" }
        func pronoun(_ count: Int) -> String { count == 1 ? "it" : "them" }
        func verb(_ count: Int, _ one: String, _ many: String) -> String { count == 1 ? one : many }
        let waiting = counts.awaitingWeekAfter.count
        let withoutWeather = counts.withoutWeather
        let crowded = counts.crowded
        let tooSoon = counts.tooSoonAfterLoggingBegan
        let withoutWeatherAround = counts.incomparable - crowded - tooSoon
        return [
            waiting > 0 ? "\(subject(waiting)) \(verb(waiting, "waits", "wait")) for the weeks after \(pronoun(waiting))" : nil,
            withoutWeather > 0
                ? "\(subject(withoutWeather)) \(verb(withoutWeather, "has", "have")) no weather "
                    + "from when \(verb(withoutWeather, "it", "they")) started"
                : nil,
            crowded > 0 ? "\(subject(crowded)) came too close to another one" : nil,
            tooSoon > 0 ? "\(subject(tooSoon)) came too soon after you started logging" : nil,
            withoutWeatherAround > 0
                ? "\(subject(withoutWeatherAround)) \(verb(withoutWeatherAround, "has", "have")) no weather "
                    + "from the weeks around \(pronoun(withoutWeatherAround))"
                : nil
        ].compactMap(\.self)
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

    /// How sure a pattern or an early look on `episodes` of `kind` is: "How sure: early sign", "How
    /// sure: too early to tell; 1 migraine is not a pattern.", "How sure: too early to tell; 3
    /// migraines are not a pattern yet."
    ///
    /// - Parameters:
    ///   - certainty: How sure it is.
    ///   - episodes: How many episodes it rests on, which only an early look's words count.
    ///   - kind: The kind of pain.
    static func certainty(_ certainty: Certainty, episodes: Int, kind: PainKind) -> String {
        switch certainty {
        case .tooEarlyToTell where episodes == 1: "How sure: too early to tell; \(kind.counted(1)) is not a pattern."
        case .tooEarlyToTell: "How sure: too early to tell; \(kind.counted(episodes)) are not a pattern yet."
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
        let threshold = units.number(exposure.threshold ?? 0)
        return switch exposure {
        case .busyDay: "on days with \(threshold) hours or more booked in your calendar"
        case .dayBeforeBusyDay: "the day before \(threshold) hours or more booked in your calendar"
        case .publicHoliday: "on public holidays"
        case .menstrualFlow: "on days of your period"
        case .positiveOvulationTest: "within 2 days of a positive ovulation test"
        case .unhealthyAir, .fineParticles, .ozone, .pollen, .lowHeartRateVariability, .highRestingHeartRate, .raisedWristTemperature,
             .raisedBloodPressure, .lowBloodGlucose:
            "when \(occurrence(exposure, units: units))"
        default: "after \(occurrence(exposure, units: units))"
        }
    }

    // The days of the episodes a sign came before only when it came before some and not all: at
    // most three are looked at, so that names one or two days, while "3 of your 3" needs none.
    /// One early look's sign in two sentences: which of the episodes looked at it came before, the
    /// event, and its base rate. "Before your migraine on Dec 18, the pressure fell 0.18 inHg or more
    /// over a day. That happens on about 1 in 8 of your ordinary days.", "Before 3 of your 3 latest
    /// migraines, …", "Before 2 of your 3 latest migraines (Dec 15 and Dec 11), …".
    ///
    /// - Parameters:
    ///   - sign: The event, the episodes it came before and its base rate.
    ///   - look: The look it belongs to, which says the episodes looked at.
    ///   - kind: The kind of pain.
    ///   - units: The units the threshold and the days are written in.
    static func earlySign(_ sign: EarlySign, in look: EarlyLook, kind: PainKind, units: InsightUnits) -> String {
        "\(episodesBefore(sign, in: look, kind: kind, units: units)), \(occurrence(sign.exposure, units: units)). "
            + baseRate(sign.baseRate, episodes: look.starts.count)
    }

    /// The episodes a look looks at, after "before": "your migraine on Dec 18", "your 3 latest
    /// migraines".
    private static func episodesLooked(_ look: EarlyLook, kind: PainKind, units: InsightUnits) -> String {
        if look.starts.count == 1, let only = look.starts.first {
            return "your \(kind.name) on \(units.day(only))"
        }
        return "your \(look.starts.count) latest \(kind.plural)"
    }

    /// Which of a look's episodes a sign came before, opening its sentence: "Before your migraine on
    /// Dec 18", "Before 3 of your 3 latest migraines", "Before 2 of your 3 latest migraines (Dec 15
    /// and Dec 11)".
    private static func episodesBefore(_ sign: EarlySign, in look: EarlyLook, kind: PainKind, units: InsightUnits) -> String {
        guard look.starts.count > 1 else {
            return "Before \(episodesLooked(look, kind: kind, units: units))"
        }
        let opening = "Before \(sign.episodeStarts.count) of \(episodesLooked(look, kind: kind, units: units))"
        guard sign.episodeStarts.count < look.starts.count else { return opening }
        return "\(opening) (\(sign.episodeStarts.map(units.day).formatted(.list(type: .and).locale(units.locale))))"
    }

    /// The heading over an early look at `episodes` episodes of `kind`: "Your latest migraine",
    /// "Your latest migraines".
    static func latestHeading(_ kind: PainKind, episodes: Int) -> String {
        episodes == 1 ? "Your latest \(kind.name)" : "Your latest \(kind.plural)"
    }

    /// The heading over the early signs under the latest episodes' cards: "Also before it", "Also
    /// before them".
    static func alsoBeforeHeading(episodes: Int) -> String {
        episodes == 1 ? "Also before it" : "Also before them"
    }

    // "1 in N" to the nearest whole number, as a person pictures it; "rarely" below 1 in 50, where a
    // number like "1 in 63" reads as more exact than a few months of days make it.
    /// How often the event came before the ordinary days before a look's `episodes`: "That happens
    /// on about 1 in 8 of your ordinary days.", "That rarely happens on your ordinary days.", or,
    /// never before them, "That hadn't happened on any of your ordinary days before it." ("before
    /// them" for more than one episode).
    static func baseRate(_ rate: BaseRate, episodes: Int) -> String {
        guard rate.exposedOrdinaryDays > 0 else {
            return "That hadn't happened on any of your ordinary days before \(episodes == 1 ? "it" : "them")."
        }
        guard rate.proportion >= 1.0 / 50 else { return "That rarely happens on your ordinary days." }
        return "That happens on about 1 in \(Int((1 / rate.proportion).rounded())) of your ordinary days."
    }

    /// The event as a clause of its own, in the past: "the pressure fell 6 hPa or more over a day".
    static func occurrence(_ exposure: Exposure, units: InsightUnits) -> String {
        // One switch for each source, so no one switch grows past what a reader takes in at once.
        let threshold = exposure.threshold ?? 0
        return switch exposure.source {
        case .weather, .barometer: pressureOccurrence(exposure, threshold: threshold, units: units)
            ?? weatherOccurrence(exposure, threshold: threshold, units: units)
        case .airQuality: airOccurrence(exposure, threshold: threshold, units: units)
        case .location, .calendar, .holidays: contextOccurrence(exposure, threshold: threshold, units: units)
        case .health: healthOccurrence(exposure, threshold: threshold, units: units)
        }
    }

    // Each switch below meets only the events of its own source, so a default that writes nothing
    // runs only where the switch before it has words.
    /// A change in pressure, or `nil` for any other event.
    private static func pressureOccurrence(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String? {
        switch exposure {
        case .weatherPressureFellOverDay: "the pressure fell \(units.pressure(threshold)) or more over a day"
        case .weatherPressureRoseOverDay: "the pressure rose \(units.pressure(threshold)) or more over a day"
        case .weatherPressureFellFast: "the pressure fell \(units.pressure(threshold)) or more in 3 hours"
        case .barometerPressureFellFast: "the barometer reading fell \(units.pressure(threshold)) or more in 3 hours"
        case .barometerPressureRoseFast: "the barometer reading rose \(units.pressure(threshold)) or more in 3 hours"
        default: nil
        }
    }

    /// A change in the weather's other conditions.
    private static func weatherOccurrence(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String {
        switch exposure {
        case .temperatureRoseOverDay: "the temperature rose \(units.temperatureChange(threshold)) or more over a day"
        case .temperatureFellOverDay: "the temperature fell \(units.temperatureChange(threshold)) or more over a day"
        case .humidityRoseOverDay: "the humidity rose \(units.number(threshold)) points or more over a day"
        case .gustsPickedUp: "the wind's gusts picked up by \(units.speed(threshold)) or more over 12 hours"
        case .wetDay: "\(units.rain(threshold)) or more of rain or snow fell over a day"
        default: ""
        }
    }

    /// The air.
    private static func airOccurrence(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String {
        switch exposure {
        case .unhealthyAir: "the air quality index was \(units.number(threshold)) or more"
        case .fineParticles: "fine particles (PM2.5) were at \(units.number(threshold)) µg/m³ or more"
        case .ozone: "ozone was at \(units.number(threshold)) µg/m³ or more"
        case .pollen: "pollen was at \(units.number(threshold)) grains per cubic meter or more"
        default: ""
        }
    }

    /// Travel, the calendar and the holidays.
    private static func contextOccurrence(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String {
        switch exposure {
        case .timeZoneShift: "travel moved your time zone by \(units.number(threshold)) hours or more over 3 days"
        case .elevationChange: "you went up or down \(units.height(threshold)) or more in a day"
        case .busyDay: "the day had \(units.number(threshold)) hours or more booked in your calendar"
        case .dayBeforeBusyDay: "the next day had \(units.number(threshold)) hours or more booked in your calendar"
        case .publicHoliday: "it was a public holiday"
        default: ""
        }
    }

    // What the person's own body and habits did, against their usual where it says so, in the words
    // Health uses. Nothing here says what to do about it: the note under the title sends them to
    // their doctor.
    /// Sleep, the heart, the drinks, the steps and the period, from Health.
    private static func healthOccurrence(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String {
        switch exposure {
        case .shortSleep: "your last sleep lasted under \(units.number(threshold)) hours"
        case .lowHeartRateVariability: "your heart rate variability was \(units.number(threshold))% or more below your usual"
        case .highRestingHeartRate: "your resting heart rate was \(units.number(threshold)) beats a minute or more above your usual"
        case .raisedWristTemperature: "your wrist temperature was \(units.temperatureChange(threshold)) or more above your usual"
        case .alcoholicDrinks: "you had \(units.number(threshold)) or more alcoholic drinks in a day"
        case .extraCaffeine: "you had \(units.number(threshold)) mg or more of caffeine above your usual in a day"
        case .fewerSteps: "you took half your usual steps or fewer in a day"
        case .menstrualFlow: "it was a day of your period"
        default: sleepAndDietOccurrence(exposure, threshold: threshold, units: units)
        }
    }

    /// The sleep's timing, stages and breathing, and what the person ate and drank, from Health.
    private static func sleepAndDietOccurrence(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String {
        switch exposure {
        case .lateBedtime: "you went to bed \(units.number(threshold)) hours or more later than usual"
        case .lateWaking: "you woke \(units.number(threshold)) hours or more later than usual"
        case .lessDeepSleep: "your deep sleep was \(units.number(threshold))% or more below your usual"
        case .moreBreathingDisturbances:
            "your breathing disturbances in sleep were \(units.number(threshold)) an hour or more above your usual"
        case .extraSodium: "you had \(units.number(threshold)) mg or more of sodium above your usual in a day"
        case .extraSugar: "you had \(units.number(threshold)) g or more of sugar above your usual in a day"
        case .longTimeWithoutFood: "\(units.number(threshold)) hours or more had passed in the daytime since you last logged food"
        case .lessWater: "you had half your usual water or less in a day"
        default: bodyOccurrence(exposure, threshold: threshold, units: units)
        }
    }

    // The blood glucose in mg/dL, the unit Health reads it in for the app, whatever the person's.
    /// The vitals, the sound and the sun around the person, the cycle and the prodrome, from Health.
    private static func bodyOccurrence(_ exposure: Exposure, threshold: Double, units: InsightUnits) -> String {
        switch exposure {
        case .raisedBloodPressure: "your systolic blood pressure was \(units.number(threshold)) mmHg or more above your usual"
        case .lowBloodGlucose: "your blood glucose was under \(units.number(threshold)) mg/dL"
        case .highHeartRateNotification: "you had a high heart rate notification in a day"
        case .loudHeadphones: "your headphones averaged \(units.number(threshold)) decibels or more over a day"
        case .highUVIndex: "the UV index you were out in reached \(units.number(threshold)) or more"
        case .positiveOvulationTest: "an ovulation test was positive within 2 days"
        case .prodromeSymptoms: "you noted fatigue, mood or appetite changes, nausea or aches in a day"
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

extension String {
    /// The string with its first letter in upper case: "4 wait…" stays, "it has…" becomes "It has…".
    fileprivate var capitalizingFirstLetter: String {
        prefix(1).uppercased() + dropFirst()
    }
}
