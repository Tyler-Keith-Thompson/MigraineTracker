import Foundation
import MigraineLog
import MigrainePrediction
import PressureUnits

// The pressure's sizes in the person's unit and the rest in words: a sentence under the risk has
// room for one or two numbers, and the pressure is the one the screen already shows in that unit.
// Rejected: every driver's size, the temperature's in the person's temperature unit too, which made
// a paragraph of the explanation of one level.
/// What the home screen says under the risk of the person's main kind of pain to explain it: whether
/// the weather around now looks like the weather around their episodes of the kind, and how.
///
/// "The forecast looks like the days of your 2 migraines: pressure falling 0.21 inHg over the next 12
/// hours, temperature dropping over the next 6 hours." "Nothing in the forecast looks like your
/// migraine days." When the forecast couldn't be read, "The last day looks like …" and "Nothing in
/// the last day looks like …". Or, before any episode can be compared, that it needs a few more days
/// of logging, or, when the episodes come too close together for more logging to help, that they
/// do.
struct MigraineMatchSentence: Equatable {
    /// The reason in a line, under the risk's badge: "The forecast looks like your migraine days.",
    /// "Nothing in the forecast looks like your migraine days.", "Not enough logging yet to compare
    /// with your migraine days.", "Your migraines come too close together to compare with other days."
    let summary: String
    /// The sentence as the screen shows it.
    let text: String
    /// The sentence as VoiceOver says it, the units in words.
    let accessibilityText: String

    /// The sentence for `match`, of the episodes of `kind`, its pressures in `unit`, written for
    /// `locale`.
    ///
    /// - Parameters:
    ///   - match: How the weather around now compares with the episodes'.
    ///   - kind: The kind of pain the episodes are of.
    ///   - unit: The unit pressures show in.
    ///   - locale: The language and region the numbers are written for.
    init(_ match: MigraineMatch, of kind: PainKind, unit: PressureUnit, locale: Locale) {
        let comparison: MatchComparison
        switch match {
        case .compared(let compared):
            comparison = compared
        case .cannotCompareYet:
            let sentence = "Headfront needs a few more days of logging to compare the forecast with your \(kind.name) days."
            self.init(summary: "Not enough logging yet to compare with your \(kind.name) days.", text: sentence, accessibilityText: sentence)
            return
        case .tooCloseTogether:
            // Why there is no comparison, and no promise that logging more will bring one: it won't
            // while the episodes keep coming this often.
            let sentence = "Your \(kind.plural) come too close together for Headfront to find enough days without one "
                + "to compare the forecast with."
            self.init(
                summary: "Your \(kind.plural) come too close together to compare with other days.",
                text: sentence,
                accessibilityText: sentence
            )
            return
        }
        // What was compared, named: the forecast when its hours were weighed, the last day when the
        // forecast couldn't be read and the history alone was compared.
        let compared = comparison.comparesForecast ? "the forecast" : "the last day"
        let opening = comparison.comparesForecast ? "The forecast" : "The last day"
        let matched = comparison.matches.count
        guard matched > 0 else {
            let sentence = "Nothing in \(compared) looks like your \(kind.name) days."
            self.init(summary: sentence, text: sentence, accessibilityText: sentence)
            return
        }
        let head = "\(opening) looks like \(Self.days(matched: matched, of: comparison.episodes.count, kind: kind))"
        let summary = "\(opening) looks like your \(kind.name) days."
        let phrases = comparison.drivers.compactMap { feature in
            comparison.nowValue(of: feature).map { feature.phrase(now: $0, unit: unit, locale: locale) }
        }
        guard !phrases.isEmpty else {
            self.init(summary: summary, text: head + ".", accessibilityText: head + ".")
            return
        }
        self.init(
            summary: summary,
            text: head + ": " + phrases.map(\.written).joined(separator: ", ") + ".",
            accessibilityText: head + ": " + phrases.map(\.spoken).joined(separator: ", ") + "."
        )
    }

    private init(summary: String, text: String, accessibilityText: String) {
        self.summary = summary
        self.text = text
        self.accessibilityText = accessibilityText
    }

    /// The days the forecast looks like: "the day of your migraine", "the days of your 2 migraines",
    /// "the days of 2 of your 3 migraines".
    private static func days(matched: Int, of compared: Int, kind: PainKind) -> String {
        switch (matched, compared) {
        case (1, 1): "the day of your \(kind.name)"
        case (_, compared) where matched == compared: "the days of your \(kind.counted(matched))"
        case (1, _): "the day of 1 of your \(kind.counted(compared))"
        default: "the days of \(matched) of your \(kind.counted(compared))"
        }
    }
}

/// A driver of a match as the sentence writes it and VoiceOver says it.
private struct DriverPhrase {
    let written: String
    let spoken: String
}

extension MatchComparison {
    // The first match's, the closest: each match's now is the same window, so any would do.
    /// The value of `feature` now, from the closest match's drivers.
    fileprivate func nowValue(of feature: WindowFeature) -> Double? {
        matches.lazy.flatMap(\.drivers).first { $0.feature == feature }?.now
    }
}

extension WindowFeature {
    /// What this feature at `now` says: "pressure falling 0.21 inHg over the next 12 hours",
    /// "temperature dropping over the last 6 hours".
    fileprivate func phrase(now: Double, unit: PressureUnit, locale: Locale) -> DriverPhrase {
        switch self {
        case .pressureLowNext24Hours: return Self.pressureFallToLow(now, unit: unit, locale: locale)
        case .pressureLowLevel: return Self.pressureLow(now, unit: unit, locale: locale)
        default: break
        }
        // A table rather than a case each: the 21 changes differ only in what changed and over when.
        let change = Self.changes[self] ?? ChangeWords(quantity: .pressure, span: "")
        switch change.quantity {
        case .pressure: return Self.pressureChange(now, span: change.span, unit: unit, locale: locale)
        case .temperature: return Self.words("temperature", now, falling: "dropping", span: change.span)
        case .humidity: return Self.words("humidity", now, falling: "falling", span: change.span)
        }
    }

    /// Every change feature's words; the two pressure-low features have phrases of their own.
    private static let changes: [WindowFeature: ChangeWords] = [
        .pressureChangeLast3Hours: ChangeWords(quantity: .pressure, span: "over the last 3 hours"),
        .pressureChangeLast6Hours: ChangeWords(quantity: .pressure, span: "over the last 6 hours"),
        .pressureChangeLast12Hours: ChangeWords(quantity: .pressure, span: "over the last 12 hours"),
        .pressureChangeLast24Hours: ChangeWords(quantity: .pressure, span: "over the last 24 hours"),
        .pressureChangeNext6Hours: ChangeWords(quantity: .pressure, span: "over the next 6 hours"),
        .pressureChangeNext12Hours: ChangeWords(quantity: .pressure, span: "over the next 12 hours"),
        .pressureChangeNext24Hours: ChangeWords(quantity: .pressure, span: "over the next 24 hours"),
        .temperatureChangeLast3Hours: ChangeWords(quantity: .temperature, span: "over the last 3 hours"),
        .temperatureChangeLast6Hours: ChangeWords(quantity: .temperature, span: "over the last 6 hours"),
        .temperatureChangeLast12Hours: ChangeWords(quantity: .temperature, span: "over the last 12 hours"),
        .temperatureChangeLast24Hours: ChangeWords(quantity: .temperature, span: "over the last 24 hours"),
        .temperatureChangeNext6Hours: ChangeWords(quantity: .temperature, span: "over the next 6 hours"),
        .temperatureChangeNext12Hours: ChangeWords(quantity: .temperature, span: "over the next 12 hours"),
        .temperatureChangeNext24Hours: ChangeWords(quantity: .temperature, span: "over the next 24 hours"),
        .humidityChangeLast3Hours: ChangeWords(quantity: .humidity, span: "over the last 3 hours"),
        .humidityChangeLast6Hours: ChangeWords(quantity: .humidity, span: "over the last 6 hours"),
        .humidityChangeLast12Hours: ChangeWords(quantity: .humidity, span: "over the last 12 hours"),
        .humidityChangeLast24Hours: ChangeWords(quantity: .humidity, span: "over the last 24 hours"),
        .humidityChangeNext6Hours: ChangeWords(quantity: .humidity, span: "over the next 6 hours"),
        .humidityChangeNext12Hours: ChangeWords(quantity: .humidity, span: "over the next 12 hours"),
        .humidityChangeNext24Hours: ChangeWords(quantity: .humidity, span: "over the next 24 hours")
    ]

    /// A change of `hectopascals` in the pressure over `span`, its size in `unit`: "pressure falling
    /// 0.21 inHg over the next 12 hours", or "pressure steady over the next 12 hours" when it rounds
    /// to nothing.
    private static func pressureChange(_ hectopascals: Double, span: String, unit: PressureUnit, locale: Locale) -> DriverPhrase {
        let size = Measurement(value: abs(hectopascals), unit: UnitPressure.hectopascals)
        let rounded = unit.roundedChange(size)
        guard rounded.value > 0 else {
            return DriverPhrase(written: "pressure steady \(span)", spoken: "pressure steady \(span)")
        }
        let number = FloatingPointFormatStyle<Double>.number
            .grouping(.never)
            .precision(.fractionLength(unit.changeFractionLength))
            .locale(locale)
        let way = hectopascals < 0 ? "falling" : "rising"
        let written = "\(rounded.value.formatted(number)) \(rounded.unit.symbol)"
        let spoken = rounded.formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: number).locale(locale))
        return DriverPhrase(written: "pressure \(way) \(written) \(span)", spoken: "pressure \(way) \(spoken) \(span)")
    }

    /// The pressure's fall of `hectopascals` to its low of the next day, its size in `unit`: "pressure
    /// falling 0.35 inHg to a low within a day", or "no lower pressure within a day" when it doesn't
    /// fall.
    private static func pressureFallToLow(_ hectopascals: Double, unit: PressureUnit, locale: Locale) -> DriverPhrase {
        let size = Measurement(value: abs(hectopascals), unit: UnitPressure.hectopascals)
        guard hectopascals < 0, unit.roundedChange(size).value > 0 else {
            return DriverPhrase(written: "no lower pressure within a day", spoken: "no lower pressure within a day")
        }
        return pressureChange(hectopascals, span: "to a low within a day", unit: unit, locale: locale)
    }

    /// The pressure's low of the next day, `hectopascals`, in `unit`: "a low of 29.62 inHg within a
    /// day".
    private static func pressureLow(_ hectopascals: Double, unit: PressureUnit, locale: Locale) -> DriverPhrase {
        let low = Measurement(value: hectopascals, unit: UnitPressure.hectopascals).formatted(PressureFormatStyle(unit: unit, locale: locale))
        return DriverPhrase(written: "a low of \(low.digits) \(low.symbol) within a day", spoken: "a low of \(low.spoken) within a day")
    }

    /// A change of `change` in `quantity` over `span`, in words alone: "temperature dropping over the
    /// next 6 hours", "humidity rising over the last 3 hours".
    private static func words(_ quantity: String, _ change: Double, falling: String, span: String) -> DriverPhrase {
        let way = change < 0 ? falling : change > 0 ? "rising" : "steady"
        let phrase = "\(quantity) \(way) \(span)"
        return DriverPhrase(written: phrase, spoken: phrase)
    }
}

extension PainKind {
    /// The kind's first entry, after "your": "first migraine", "first episode of joint pain".
    var first: String {
        switch self {
        case .migraine, .headache: "first \(name)"
        case .jointPain, .backPain, .other: "first episode of \(name)"
        }
    }
}

/// What a change feature measures.
private enum ChangeQuantity { case pressure, temperature, humidity }

/// What a change feature measures, and over when.
private struct ChangeWords {
    let quantity: ChangeQuantity
    let span: String
}
