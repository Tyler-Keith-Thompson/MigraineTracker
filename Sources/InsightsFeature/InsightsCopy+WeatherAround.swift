// The words of the summary of the weather around the latest episodes, beside InsightsCopy.swift and
// InsightsCopy+EpisodeCard.swift, each card's lines: one file of all would run past SwiftLint's
// file length.
// The summary says what the episodes shared whether or not it is rare at their hour, and how often
// the person's ordinary days do the same only as a short qualifier, so a common evening cooling is
// still said, with the note that evenings often cool too. Nothing here names an aura: not everyone
// who has migraines has them.

import Foundation
import InsightsModule
import MigraineLog
import PressureUnits
import SummaryWriting

extension InsightsCopy {
    /// What the screen says when the history holds no change of the weather around the latest
    /// episodes and no rare event came before them: "Checked 26 things; none were unusual for you
    /// before these migraines."; with nothing checked, that it needs more days: "Headfront needs a
    /// few more days of logging to compare this migraine with your ordinary days."
    static func nothingUnusual(checked: Int, episodes: Int, kind: PainKind) -> String {
        let which = episodes == 1 ? "this \(kind.episode)" : "these \(kind.plural)"
        guard checked > 0 else {
            return "Headfront needs a few more days of logging to compare \(which) with your ordinary days."
        }
        let things = checked == 1 ? "1 thing" : "\(checked) things"
        return "Checked \(things); none were unusual for you before \(which)."
    }

    /// The one line under the summary that says which hours the cards read.
    static let windowNote = "Each change is the biggest up to 8 hours after the logged time; the low looks a day ahead."

    /// What the latest episodes had in common, in a few sentences: "Around both your migraines, the
    /// pressure was falling and kept falling for about 15 hours, to the lowest of the week (about
    /// 29.65 inHg). The temperature dropped about 20 °F and the humidity rose about 30 points, all
    /// within the same 6 hours; evenings often cool and turn damp like this too. On Dec 12 the
    /// temperature and the humidity did the same, but the pressure stopped falling near 29.94 inHg,
    /// and no migraine came."; `nil` when no episode has a change of the weather around it.
    static func summary(_ around: WeatherAround, kind: PainKind, units: InsightUnits) -> String? {
        let sentences = summarySentences(around, kind: kind, units: units)
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// The summary for a writer to put in its own words: each sentence a fact, and the template;
    /// `nil` when no episode has a change of the weather around it.
    static func summaryDraft(_ around: WeatherAround, kind: PainKind, units: InsightUnits) -> SummaryDraft? {
        let sentences = summarySentences(around, kind: kind, units: units)
        return sentences.isEmpty ? nil : SummaryDraft(facts: sentences, template: sentences.joined(separator: " "))
    }

    // The first part of the weather opens the summary and the rest share one sentence, so two or
    // three sentences say it all; a part around fewer episodes than the first says how many.
    /// The summary's sentences: the first part the episodes shared, the rest, and the nearest
    /// ordinary day that matched in part; what held steady, went the other way or differed when they
    /// shared nothing; none when no episode has a change of the weather around it.
    private static func summarySentences(_ around: WeatherAround, kind: PainKind, units: InsightUnits) -> [String] {
        guard !around.episodes.isEmpty else { return [] }
        let summary = around.summary
        let part = partOfDay(summary.starts, units: units)
        let clauses = summaryClauses(summary, units: units)
        guard let top = clauses.map(\.episodes).max(), let first = clauses.first else {
            return unchanged(around, kind: kind, units: units)
        }
        func count(_ episodes: Int) -> String {
            episodes < top ? " around \(episodes) of them" : ""
        }
        let opening = Self.around(top, of: summary.episodes, kind: kind)
        var sentences = ["\(opening) \(first.words)\(count(first.episodes))\(qualifier(first.changes, part: part, units: units))."]
        let rest = clauses.dropFirst()
        if !rest.isEmpty {
            let list = ListFormatStyle<StringStyle, [String]>.list(type: .and).locale(units.locale)
            let words = rest.map { "\($0.words)\(count($0.episodes))" }.formatted(list).capitalizedFirst
            let together = summary.together.map { ", all within the same 6 hours\(count($0))" } ?? ""
            sentences.append("\(words)\(together)\(qualifier(rest.flatMap(\.changes), part: part, units: units)).")
        }
        if let miss = summary.nearMiss, let words = nearMiss(miss, in: summary, kind: kind, units: units) {
            sentences.append(words)
        }
        return sentences
    }

    // Only the parts the history holds a change of: a history of the pressure alone says nothing of
    // the air's temperature. A part is steady only when every card shows it steady, and the pressure
    // only when no card's low is a hectopascal or more below, so the words never claim a calm a card
    // contradicts.
    /// The sentences a summary says when the episodes shared no fall, drop, rise or low: each part
    /// that went the other way around most of them, each that held steady around every one, and each
    /// that differed: "Around both your migraines, the temperature rose about 9 °F. The pressure and
    /// the humidity didn't change much."; none when no episode has a change of any part of the
    /// weather around it.
    private static func unchanged(_ around: WeatherAround, kind: PainKind, units: InsightUnits) -> [String] {
        let episodes = around.summary.episodes
        var otherWay: [(episodes: Int, words: String)] = []
        var steady: [String] = []
        var differed: [String] = []
        for quantity in WeatherQuantity.allCases {
            let changes = around.episodes.compactMap { episode in episode.around.first { $0.quantity == quantity } }
            guard !changes.isEmpty else { continue }
            let lowsSteady = quantity != .pressure || around.episodes.allSatisfy { $0.low?.isNotable != true }
            let sizes = changes.filter { !$0.isSteady && $0.wentOtherWay }.map(\.change)
            if changes.allSatisfy(\.isSteady), lowsSteady {
                steady.append("the \(quantity.name)")
            } else if sizes.count * 2 > episodes, let typical = sizes.median {
                otherWay.append((sizes.count, quantity.otherWayWords(abs(typical), units: units)))
            } else if around.episodes.count > 1 {
                differed.append("the \(quantity.name)")
            }
        }
        let list = ListFormatStyle<StringStyle, [String]>.list(type: .and).locale(units.locale)
        let differs = "differed from one \(kind.episode) to the next."
        var sentences: [String] = []
        if let top = otherWay.map(\.episodes).max() {
            let words = otherWay.map { $0.words + ($0.episodes < top ? " around \($0.episodes) of them" : "") }
            sentences.append("\(Self.around(top, of: episodes, kind: kind)) \(words.formatted(list)).")
            if !steady.isEmpty {
                sentences.append("\(steady.formatted(list).capitalizedFirst) didn't change much.")
            }
        } else if !steady.isEmpty {
            sentences.append("\(Self.around(episodes, of: episodes, kind: kind)) \(steady.formatted(list)) didn't change much.")
        }
        if !differed.isEmpty {
            sentences.append(sentences.isEmpty
                ? "\(Self.around(episodes, of: episodes, kind: kind)) the weather \(differs)"
                : "\(differed.formatted(list).capitalizedFirst) \(differs)")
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

    /// Each part of the weather the episodes shared, as a clause: the pressure, then the temperature,
    /// then the humidity.
    private static func summaryClauses(_ summary: WeatherSummary, units: InsightUnits) -> [SummaryClause] {
        let byChange = Dictionary(uniqueKeysWithValues: summary.changes.map { ($0.change, $0) })
        var clauses: [SummaryClause] = []
        if let pressure = pressureClause(summary, fell: byChange[.pressureFell], units: units) {
            clauses.append(pressure)
        }
        if let drop = byChange[.temperatureFell] {
            let size = units.temperatureChange(abs(drop.typicalSize), fractionLength: 0)
            clauses.append(SummaryClause(episodes: drop.episodes, words: "the temperature dropped about \(size)", changes: [drop]))
        }
        if let rise = byChange[.humidityRose] {
            clauses.append(SummaryClause(
                episodes: rise.episodes,
                words: "the humidity rose about \(units.humidityChange(rise.typicalSize))",
                changes: [rise]
            ))
        }
        return clauses
    }

    /// What the pressure did around the episodes: where it kept falling to after them, else how far
    /// it fell; `nil` when they shared neither.
    private static func pressureClause(_ summary: WeatherSummary, fell: SharedChange?, units: InsightUnits) -> SummaryClause? {
        if let low = summary.low {
            let hours = low.typicalHours == 1 ? "1 hour" : "\(low.typicalHours) hours"
            let level = units.pressureLevel(low.typicalLevel)
            let reached = if low.lowestOfWeek * 2 > summary.episodes {
                "the lowest of the week (about \(level))"
            } else if low.belowTenthPercentile * 2 > summary.episodes {
                "one of your lowest readings (about \(level))"
            } else {
                "about \(level)"
            }
            let falling = fell == nil ? "kept falling" : "was falling and kept falling"
            return SummaryClause(
                episodes: min(fell?.episodes ?? low.episodes, low.episodes),
                words: "the pressure \(falling) for about \(hours), to \(reached)",
                changes: [fell].compactMap(\.self)
            )
        }
        guard let fell else { return nil }
        return SummaryClause(
            episodes: fell.episodes,
            words: "the pressure fell about \(units.pressure(abs(fell.typicalSize))) over \(fell.hours) hours",
            changes: [fell]
        )
    }

    // Short, after a semicolon, and only where the ordinary days say something: a change between a
    // quarter and half of them make is neither, and one without a week of days has no answer.
    /// How ordinary `changes` are at the episodes' hours, as a clause: "; evenings often cool like
    /// this too", "; that's unusual for your evenings", or both; empty when none is rare or common.
    private static func qualifier(_ changes: [SharedChange], part: String, units: InsightUnits) -> String {
        let list = ListFormatStyle<StringStyle, [String]>.list(type: .and).locale(units.locale)
        let common = changes.filter(\.isCommon).map(\.change.ordinaryVerb)
        let rare = changes.filter(\.isRare).map(\.change.ordinaryVerb)
        switch (common.isEmpty, rare.isEmpty) {
        case (true, true): return ""
        case (false, true): return "; \(part) often \(common.formatted(list)) like this too"
        case (true, false): return "; that's unusual for your \(part)"
        case (false, false): return "; \(part) often \(common.formatted(list)) like this too, but seldom \(rare.formatted(list)) like this"
        }
    }

    // By the part of the weather: a day that cooled as much but didn't turn as damp still didn't do
    // what the air did around the episodes.
    /// The nearest ordinary day that matched in part: "On Dec 12 the temperature and the humidity did
    /// the same, but the pressure stopped falling near 29.94 inHg, and no migraine came."; `nil` when
    /// no part of the weather matched whole, or none missed.
    private static func nearMiss(_ miss: NearMiss, in summary: WeatherSummary, kind: PainKind, units: InsightUnits) -> String? {
        let parts = WeatherQuantity.allCases.compactMap { quantity -> (quantity: WeatherQuantity, matched: Bool)? in
            let shared = summary.changes.map(\.change).filter { $0.quantity == quantity }
            let low = quantity == .pressure ? miss.matchedLow : nil
            guard !shared.isEmpty || low != nil else { return nil }
            return (quantity, shared.allSatisfy(miss.matched.contains) && low != false)
        }
        let matched = parts.filter(\.matched).map { "the \($0.quantity.name)" }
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

    /// The part of the day every one of `starts` falls in, plural ("evenings"), or "days at those
    /// hours" when they fall in different parts.
    private static func partOfDay(_ starts: [Date], units: InsightUnits) -> String {
        let parts = Set(starts.map { partOfDay(units.hourOfDay($0)) })
        return parts.count == 1 ? parts.first ?? "days at those hours" : "days at those hours"
    }

    /// The part of the day an hour falls in, plural: "mornings" from 5:00, "afternoons" from noon,
    /// "evenings" from 17:00, "nights" from 21:00.
    static func partOfDay(_ hour: Int) -> String {
        switch hour {
        case 5 ..< 12: "mornings"
        case 12 ..< 17: "afternoons"
        case 17 ..< 21: "evenings"
        default: "nights"
        }
    }
}

/// One part of the weather in a summary: how many episodes it came around, what it did, and the
/// shared changes its words say.
private struct SummaryClause {
    /// How many of the episodes it came around.
    let episodes: Int
    /// What it did: "the temperature dropped about 20 °F".
    let words: String
    /// The shared changes it says, whose rates the qualifier reads.
    let changes: [SharedChange]
}

extension WeatherChange {
    /// What ordinary days do when they make the change, after "often" or "seldom": "cool".
    fileprivate var ordinaryVerb: String {
        switch self {
        case .pressureFell: "see the pressure fall"
        case .temperatureFell: "cool"
        case .humidityRose: "turn damp"
        }
    }
}

extension QuantityChange {
    /// Whether the change went the other way from the one a summary shares: the pressure or the
    /// temperature rose, or the humidity fell.
    fileprivate var wentOtherWay: Bool {
        quantity == .humidity ? change < 0 : change > 0
    }
}

extension WeatherQuantity {
    /// How a summary says the quantity went the other way from the one it shares by `size`: "the
    /// pressure rose about 0.18 inHg", "the temperature rose about 9 °F", "the humidity fell about
    /// 12 points".
    fileprivate func otherWayWords(_ size: Double, units: InsightUnits) -> String {
        switch self {
        case .pressure: "the pressure rose about \(units.pressure(size))"
        case .temperature: "the temperature rose about \(units.temperatureChange(size, fractionLength: 0))"
        case .humidity: "the humidity fell about \(units.humidityChange(size))"
        }
    }

    /// The part of the weather in a summary or a card's line: "pressure".
    var name: String {
        switch self {
        case .pressure: "pressure"
        case .temperature: "temperature"
        case .humidity: "humidity"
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
}

extension Array where Element == Double {
    /// The median, the mean of the middle two for an even count; `nil` when empty.
    fileprivate var median: Double? {
        guard !isEmpty else { return nil }
        let sorted = sorted()
        let middle = count / 2
        return count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

extension String {
    /// The string with its first character uppercased: "The pressure".
    fileprivate var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}
