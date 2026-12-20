// The words of the weather around the latest episodes, the summary above their cards and each
// card's lines, beside InsightsCopy.swift: one file of both would run past SwiftLint's file length.
// The time a person logs is only roughly when the pain began, so every card says so before it reads
// the hours after as well as those before. Nothing here names an aura: not everyone who has
// migraines has them.

import Foundation
import InsightsModule
import MigraineLog
import PressureUnits
import SummaryWriting

extension InsightsCopy {
    /// What the screen says when nothing about the latest episodes was unusual: "Checked 26 things;
    /// none were unusual for you before these migraines."
    static func nothingUnusual(checked: Int, episodes: Int, kind: PainKind) -> String {
        let things = checked == 1 ? "1 thing" : "\(checked) things"
        let which = episodes == 1 ? "this \(kind.episode)" : "these \(kind.plural)"
        return "Checked \(things); none were unusual for you before \(which)."
    }

    /// What the latest episodes had in common, in a few sentences: "Around both your migraines, the
    /// pressure was falling and kept falling for about 15 hours, to the lowest of the week (about
    /// 29.65 inHg). The temperature also dropped about 18 °F over 6 hours, and the humidity rose
    /// about 25 points over 6 hours. On Dec 18 the temperature and the humidity did the same, but the
    /// pressure stopped falling near 29.94 inHg, and no migraine came."; `nil` when they shared
    /// nothing unusual.
    static func summary(_ summary: WeatherSummary, kind: PainKind, units: InsightUnits) -> String? {
        let sentences = summarySentences(summary, kind: kind, units: units)
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// The summary for a writer to put in its own words: each sentence a fact, and the template.
    static func summaryDraft(_ summary: WeatherSummary, kind: PainKind, units: InsightUnits) -> SummaryDraft? {
        let sentences = summarySentences(summary, kind: kind, units: units)
        return sentences.isEmpty ? nil : SummaryDraft(facts: sentences, template: sentences.joined(separator: " "))
    }

    /// The early signs a look shows beside the summary: those whose change the summary's words don't
    /// already say ("the pressure kept falling" says the pressure's falls over a day and in 3 hours).
    static func signsNotInSummary(_ signs: [EarlySign], summary: WeatherSummary, units: InsightUnits) -> [EarlySign] {
        let named = Set(summaryClauses(summary, units: units).flatMap(\.names))
        return signs.filter { sign in sign.exposure.weatherChange.map(named.contains) != true }
    }

    // The three together say no more than the other clauses once those name all three parts, so
    // they then close the group in a short sentence; otherwise they are a clause of their own, so
    // the summary says something whenever the episodes shared anything.
    /// The summary's sentences: one for each count of episodes its changes came around, the three
    /// together, and the nearest ordinary day that matched in part; none when they shared nothing.
    private static func summarySentences(_ summary: WeatherSummary, kind: PainKind, units: InsightUnits) -> [String] {
        let clauses = summaryClauses(summary, units: units)
        guard let top = clauses.map(\.episodes).max() else { return [] }
        let counts = Array(Set(clauses.map(\.episodes))).sorted(by: >)
        var sentences = counts.flatMap { count -> [String] in
            let group = clauses.filter { $0.episodes == count }
            let opening = count == top ? around(count, of: summary.episodes, kind: kind) : "Around \(count) of them,"
            return groupSentences(group, opening: opening)
        }
        if let together = summary.changes.first(where: { $0.event == .pressureFellAsAirCooledAndDampened }),
           !clauses.contains(where: \.isTogether) {
            let opening = together.episodes == top ? "" : "Around \(together.episodes) of them, "
            sentences.append("\(opening)\(opening.isEmpty ? "All" : "all") three came within the same 6 hours.")
        }
        if let miss = summary.nearMiss, let words = nearMiss(miss, in: summary, kind: kind, units: units) {
            sentences.append(words)
        }
        return sentences
    }

    /// The episodes a summary's first sentence opens on: "Around your migraine,", "Around both your
    /// migraines,", "Around all 3 of your latest migraines,", "Around 2 of your 3 latest migraines,".
    private static func around(_ count: Int, of episodes: Int, kind: PainKind) -> String {
        if episodes == 1 {
            return "Around your \(kind.name),"
        }
        if count == episodes {
            return episodes == 2 ? "Around both your \(kind.plural)," : "Around all \(episodes) of your latest \(kind.plural),"
        }
        return "Around \(count) of your \(episodes) latest \(kind.plural),"
    }

    /// A group's sentences: the first clause after `opening`, the rest in one sentence, its first
    /// saying "also".
    private static func groupSentences(_ group: [SummaryClause], opening: String) -> [String] {
        guard let first = group.first else { return [] }
        let rest = group.dropFirst().enumerated().map { index, clause in
            index == 0 ? "\(clause.subject.capitalizedFirst) also \(clause.predicate)" : "\(clause.subject) \(clause.predicate)"
        }
        let opened = "\(opening) \(first.subject) \(first.predicate)."
        return rest.isEmpty ? [opened] : [opened, rest.joined(separator: ", and ") + "."]
    }

    /// Each part of the weather the episodes shared, as a clause: the pressure, then the temperature,
    /// then the humidity, then the three together unless the others already name all three.
    private static func summaryClauses(_ summary: WeatherSummary, units: InsightUnits) -> [SummaryClause] {
        func shared(_ event: HourMatchedEvent) -> SharedChange? {
            summary.changes.first { $0.event == event }
        }
        var clauses: [SummaryClause] = []
        if let pressure = pressureClause(summary, units: units) {
            clauses.append(pressure)
        }
        if let drop = shared(.temperatureDroppedOverSixHours) ?? shared(.temperatureDroppedOverThreeHours),
           let size = drop.typicalSize, let hours = drop.event.hours {
            let predicate = "dropped about \(units.temperatureChange(abs(size), fractionLength: 0)) over \(hours) hours"
            clauses.append(SummaryClause(episodes: drop.episodes, subject: "the temperature", predicate: predicate, names: [.temperatureFell]))
        }
        if let rise = shared(.humidityRoseOverSixHours) ?? shared(.humidityRoseOverThreeHours),
           let size = rise.typicalSize, let hours = rise.event.hours {
            clauses.append(SummaryClause(
                episodes: rise.episodes,
                subject: "the humidity",
                predicate: "rose about \(units.humidityChange(size)) over \(hours) hours",
                names: [.humidityRose]
            ))
        }
        let all = Set(WeatherChange.allCases)
        if let together = shared(.pressureFellAsAirCooledAndDampened), let hours = together.event.hours,
           !Set(clauses.flatMap(\.names)).isSuperset(of: all) {
            clauses.append(SummaryClause(
                episodes: together.episodes,
                subject: "the pressure",
                predicate: "fell as the temperature dropped and the humidity rose, all within \(hours) hours",
                names: all,
                isTogether: true
            ))
        }
        return clauses
    }

    /// What the pressure did around the episodes, or `nil` when they shared nothing of it.
    private static func pressureClause(_ summary: WeatherSummary, units: InsightUnits) -> SummaryClause? {
        let fell = summary.changes.first { $0.event == .pressureFellOverTwelveHours }
        let lowEvent = summary.changes.first { $0.event == .pressureLow }
        if let low = summary.low {
            let hours = low.typicalHours == 1 ? "1 hour" : "\(low.typicalHours) hours"
            let level = units.pressureLevel(low.typicalLevel)
            let reached = if low.lowestOfWeek * 2 > summary.episodes {
                "the lowest of the week (about \(level))"
            } else if lowEvent != nil || low.belowTenthPercentile * 2 > summary.episodes {
                "one of your lowest readings (about \(level))"
            } else {
                "about \(level)"
            }
            let falling = fell == nil ? "kept falling" : "was falling and kept falling"
            return SummaryClause(
                episodes: min(fell?.episodes ?? low.episodes, low.episodes),
                subject: "the pressure",
                predicate: "\(falling) for about \(hours), to \(reached)",
                names: [.pressureFell]
            )
        }
        if let fell, let size = fell.typicalSize {
            let lowest = lowEvent?.typicalSize.map { ", to one of your lowest readings (about \(units.pressureLevel($0)))" } ?? ""
            return SummaryClause(
                episodes: fell.episodes,
                subject: "the pressure",
                predicate: "fell about \(units.pressure(abs(size))) over 12 hours\(lowest)",
                names: [.pressureFell]
            )
        }
        if let lowEvent, let level = lowEvent.typicalSize {
            return SummaryClause(
                episodes: lowEvent.episodes,
                subject: "the pressure",
                predicate: "was down at one of your lowest readings (about \(units.pressureLevel(level)))",
                names: []
            )
        }
        return nil
    }

    // By the part of the weather rather than by event: a day that brought the temperature's drop over
    // 3 hours but not over 6 still didn't do what the temperature did around the episodes.
    /// The nearest ordinary day that matched in part: "On Dec 18 the temperature and the humidity did
    /// the same, but the pressure stopped falling near 29.94 inHg, and no migraine came."; `nil` when
    /// no part of the weather matched whole, or none missed.
    private static func nearMiss(_ miss: NearMiss, in summary: WeatherSummary, kind: PainKind, units: InsightUnits) -> String? {
        let parts = WeatherQuantity.allCases.compactMap { quantity -> (quantity: WeatherQuantity, matched: Bool)? in
            let events = summary.changes.map(\.event).filter { $0.quantity == quantity }
            let low = quantity == .pressure ? miss.matchedLow : nil
            guard !events.isEmpty || low != nil else { return nil }
            return (quantity, events.allSatisfy(miss.matched.contains) && low != false)
        }
        let matched = parts.filter(\.matched).map(\.quantity.subject)
        let missed = parts.filter { !$0.matched }.map { missedWords($0.quantity, miss: miss, units: units) }
        guard !matched.isEmpty, !missed.isEmpty else { return nil }
        let list = ListFormatStyle<StringStyle, [String]>.list(type: .and).locale(units.locale)
        return "On \(units.day(miss.hour)) \(matched.formatted(list)) did the same, but \(missed.formatted(list)), and no \(kind.name) came."
    }

    /// What a part of the weather did on a near miss's day instead.
    private static func missedWords(_ quantity: WeatherQuantity, miss: NearMiss, units: InsightUnits) -> String {
        switch quantity {
        case .pressure:
            guard let low = miss.low else { return "the pressure didn't do the same" }
            let level = units.pressureLevel(low.lowLevel)
            return miss.fellBefore || low.keptFalling ? "the pressure stopped falling near \(level)" : "the pressure held near \(level)"
        case .temperature:
            return "the temperature didn't drop as far"
        case .humidity:
            return "the humidity didn't rise as far"
        }
    }

    /// The heading of one episode's card: "Your migraine on Dec 19".
    static func episodeHeading(_ start: Date, kind: PainKind, units: InsightUnits) -> String {
        "Your \(kind.name) on \(units.day(start))"
    }

    /// When an episode was logged, and why the hours after count: "Logged at 10:00 PM. Pain can start
    /// hours after a migraine is logged, so Headfront looks at the hours before and after."
    static func logged(_ start: Date, kind: PainKind, units: InsightUnits) -> String {
        "Logged at \(units.time(start)). Pain can start hours after \(kind.withArticle) is logged, so Headfront looks at the hours before and after."
    }

    /// The pressure at an episode's logged hour: "The pressure was 29.93 inHg then."
    static func pressureThen(_ hectopascals: Double, units: InsightUnits) -> String {
        "The pressure was \(units.pressureLevel(hectopascals)) then."
    }

    /// The heading over what came in the 24 hours before an episode: "Before".
    static let beforeHeading = "Before"

    /// The heading over what came in the hours after an episode, with how many are in the history
    /// when not all are: "After", "After (5 of 8 hours so far)".
    static func afterHeading(known: Int) -> String {
        let hours = EpisodeWeather.hoursAfter
        return known < hours ? "After (\(known) of \(hours) hours so far)" : "After"
    }

    /// One change before an episode, over its span, with how often ordinary days at the same hour
    /// changed as much: "The temperature fell 22 °F in the 6 hours before. None of your 27 ordinary
    /// nights did."
    static func change(_ change: ChangeBefore, start: Date, units: InsightUnits) -> String {
        let subject = change.quantity.subject.capitalizedFirst
        let direction = change.change < 0 ? "fell" : "rose"
        let size = switch change.quantity {
        case .pressure: units.pressure(abs(change.change))
        case .temperature: units.temperatureChange(abs(change.change), fractionLength: 0)
        case .humidity: units.humidityChange(abs(change.change))
        }
        let sentence = "\(subject) \(direction) \(size) in the \(change.hours) hours before."
        return [sentence, rate(change.rate, at: start, units: units)].compactMap(\.self).joined(separator: " ")
    }

    /// The parts of the weather a side of a card doesn't give a line of their own, in one sentence:
    /// "The pressure held steady.", "The pressure and the humidity changed as on ordinary nights.",
    /// "The pressure held steady, and the humidity changed as on ordinary nights."; `nil` with none.
    static func unremarkable(ordinary: [WeatherQuantity], steady: [WeatherQuantity], start: Date, units: InsightUnits) -> String? {
        let list = ListFormatStyle<StringStyle, [String]>.list(type: .and).locale(units.locale)
        let part = partOfDay(units.hourOfDay(start))
        let clauses = [
            steady.isEmpty ? nil : "\(steady.map(\.subject).formatted(list)) held steady",
            ordinary.isEmpty ? nil : "\(ordinary.map(\.subject).formatted(list)) changed as on ordinary \(part)"
        ].compactMap(\.self)
        guard !clauses.isEmpty else { return nil }
        return clauses.joined(separator: ", and ").capitalizedFirst + "."
    }

    /// One event in the hours after an episode, with how often it came in the same hours of ordinary
    /// days: "The temperature dropped 7 °F over 3 hours. Nights here seldom do: about 1 day in 9."
    static func eventAfter(_ occurrence: EventOccurrence, start: Date, units: InsightUnits) -> String {
        let size = occurrence.size.map(abs) ?? 0
        let hours = occurrence.event.hours ?? 0
        let event = switch occurrence.event.quantity {
        case .pressure: "The pressure fell \(units.pressure(size)) over \(hours) hours."
        case .temperature: "The temperature dropped \(units.temperatureChange(size, fractionLength: 0)) over \(hours) hours."
        case .humidity: "The humidity rose \(units.humidityChange(size)) over \(hours) hours."
        case nil: "The pressure fell as the temperature dropped and the humidity rose, all within \(hours) hours."
        }
        return [event, rate(occurrence.rate, at: start, units: units)].compactMap(\.self).joined(separator: " ")
    }

    /// What the screen says when nothing came in the hours after an episode, or none are in the
    /// history yet.
    static func nothingAfter(known: Int) -> String {
        known == 0 ? "Headfront doesn't have these hours yet." : "Nothing Headfront checks changed much."
    }

    /// Where the pressure went in the 24 hours after an episode: "Afterwards the pressure kept falling
    /// for 15 hours, to 29.64 inHg, the lowest of that week.", "So far the pressure has kept falling
    /// for 5 hours, to 29.80 inHg.", "Afterwards the pressure didn't fall any further."
    static func lowAhead(_ low: LowAhead?, units: InsightUnits) -> String {
        guard let low else { return "Headfront doesn't have the hours after it yet." }
        guard low.keptFalling else {
            return low.isComplete ? "Afterwards the pressure didn't fall any further." : "So far the pressure hasn't fallen any further."
        }
        let hours = low.hoursToLow == 1 ? "1 hour" : "\(low.hoursToLow) hours"
        let level = units.pressureLevel(low.lowLevel)
        guard low.isSettled else { return "So far the pressure has kept falling for \(hours), to \(level)." }
        let standing = low.isLowestOfWeek ? ", the lowest of that week" : low.isBelowTenthPercentile ? ", one of your lowest readings" : ""
        return "Afterwards the pressure kept falling for \(hours), to \(level)\(standing)."
    }

    // Days rather than a percentage, as the early signs say it, and by the part of the day, so the
    // comparison says it is with the same hour: "Evenings here often do". In fifths from 55 in 100,
    // where "1 day in 2" stops being near; "nearly always" from 9 in 10, where "about 5 days in 5"
    // would read as every one.
    /// How often ordinary days at an episode's clock hour did as much: "Evenings here often do: about
    /// 3 days in 5.", "Nights here seldom do: about 1 day in 8.", "Mornings here rarely do.", "None
    /// of your 40 ordinary nights did."; `nil` without a rate.
    static func rate(_ rate: BaseRate?, at start: Date, units: InsightUnits) -> String? {
        guard let rate else { return nil }
        let part = partOfDay(units.hourOfDay(start))
        let proportion = rate.proportion
        guard rate.exposedOrdinaryDays > 0 else { return "None of your \(rate.ordinaryDays) ordinary \(part) did." }
        let oneIn = Int((1 / proportion).rounded())
        return switch proportion {
        case ..<(1.0 / 50): "\(part.capitalizedFirst) here rarely do."
        case ..<0.25: "\(part.capitalizedFirst) here seldom do: about 1 day in \(oneIn)."
        case ..<0.5: "\(part.capitalizedFirst) here sometimes do: about 1 day in \(oneIn)."
        case ..<0.55: "\(part.capitalizedFirst) here often do: about 1 day in 2."
        case ..<0.9: "\(part.capitalizedFirst) here often do: about \(Int((proportion * 5).rounded())) days in 5."
        default: "\(part.capitalizedFirst) here nearly always do."
        }
    }

    /// The part of the day an hour falls in, plural: "mornings" from 5:00, "afternoons" from noon,
    /// "evenings" from 17:00, "nights" from 21:00.
    private static func partOfDay(_ hour: Int) -> String {
        switch hour {
        case 5 ..< 12: "mornings"
        case 12 ..< 17: "afternoons"
        case 17 ..< 21: "evenings"
        default: "nights"
        }
    }
}

/// One part of the weather in a summary: how many episodes it came around and what it did.
private struct SummaryClause {
    /// How many of the episodes it came around.
    let episodes: Int
    /// The part of the weather: "the pressure".
    let subject: String
    /// What it did: "dropped about 18 °F over 6 hours".
    let predicate: String
    /// The ways the weather went that its words say.
    let names: Set<WeatherChange>
    /// Whether it says the three together.
    var isTogether = false
}

extension WeatherQuantity {
    /// The part of the weather inside a sentence: "the pressure".
    fileprivate var subject: String {
        switch self {
        case .pressure: "the pressure"
        case .temperature: "the temperature"
        case .humidity: "the humidity"
        }
    }
}

extension PainKind {
    /// One entry of the kind after "this": "migraine", "headache", "episode of joint pain".
    fileprivate var episode: String {
        switch self {
        case .migraine, .headache: name
        case .jointPain, .backPain, .other: "episode of \(name)"
        }
    }

    /// One entry of the kind with its article: "a migraine", "an episode of back pain".
    fileprivate var withArticle: String {
        switch self {
        case .migraine, .headache: "a \(name)"
        case .jointPain, .backPain, .other: "an episode of \(name)"
        }
    }
}

extension String {
    /// The string with its first character uppercased: "The pressure".
    fileprivate var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}
