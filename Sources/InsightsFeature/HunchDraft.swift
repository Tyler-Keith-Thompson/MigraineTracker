import Foundation
import Hunches
import MigraineLog

// The thresholds as typed, text, rather than numbers: a person typing "29." or clearing the field to
// type again holds no number yet, and the field must show what they typed. They become numbers, in
// the hunch's units, only when it is kept.
/// A hunch as the person writes it: which kinds it is about, and its conditions, each threshold as
/// typed in the person's units.
struct HunchDraft: Hashable {
    /// The identifier of the hunch it changes, or `nil` for a new one.
    let id: UUID?
    /// The kinds of pain it is about.
    let kinds: PainKindFilter
    /// Its conditions, in the order written.
    var conditions: [Condition]

    /// One condition as written.
    struct Condition: Hashable {
        /// The series it reads.
        var series: HunchCondition.Series
        /// What of the series it reads.
        var measure: HunchCondition.Measure
        /// Which side of the threshold it holds on.
        var direction: HunchCondition.Direction
        /// The threshold as typed, in the person's unit.
        var threshold: String
        /// The threshold of the hunch it was opened from, while it is still shown as it opened, so
        /// keeping it unchanged keeps that threshold rather than its rounded digits.
        var kept: KeptThreshold?
    }

    // Kept beside the digits rather than read back from them: the digits are rounded to the unit's
    // precision, so a threshold typed in hectopascals and opened in inches of mercury would move a
    // little each time it was kept unchanged. Rejected: more digits when opened, which shows the
    // person a number they never typed.
    /// A kept hunch's threshold, in its own unit, and the digits it opened as in the units it opened in.
    struct KeptThreshold: Hashable {
        /// The threshold, in the hunch's own unit.
        let threshold: Double
        /// The digits it opened as.
        let shown: String
        /// The units it opened in.
        let units: InsightUnits
    }

    /// A new hunch about `kinds` with one condition, the weather's pressure at or below a low level.
    init(kinds: PainKindFilter, units: InsightUnits) {
        id = nil
        self.kinds = kinds
        conditions = [Condition(starting: .weatherPressure, measure: .level, units: units)]
    }

    /// `hunch` as written, its thresholds in `units`, to change.
    init(editing hunch: Hunch, units: InsightUnits) {
        id = hunch.id
        kinds = hunch.kinds
        conditions = hunch.conditions.map { condition in
            let shown = units.thresholdDigits(
                units.shownThreshold(condition.threshold, series: condition.series, measure: condition.measure),
                series: condition.series
            )
            return Condition(
                series: condition.series,
                measure: condition.measure,
                direction: condition.direction,
                threshold: shown,
                kept: KeptThreshold(threshold: condition.threshold, shown: shown, units: units)
            )
        }
    }

    /// Whether another condition may be added: fewer than ``Hunch/maximumConditionCount``.
    var canAddCondition: Bool {
        conditions.count < Hunch.maximumConditionCount
    }

    /// The hunch written, its thresholds typed in `units` converted to the hunch's own; a threshold
    /// still shown as it opened, in the units it opened in, kept as it was.
    ///
    /// - Throws: ``HunchProblem/notANumber(condition:)`` for a threshold that isn't a number,
    ///   ``HunchProblem/separator(condition:decimalSeparator:)`` for one holding a grouping separator
    ///   or a decimal point the locale doesn't write, ``HunchProblem/negativeChange(condition:)`` for
    ///   a change's below 0, each counting conditions from 1, or ``HunchProblem/noConditions`` or
    ///   ``HunchProblem/tooManyConditions``.
    func hunch(units: InsightUnits) throws(HunchProblem) -> Hunch {
        var made: [HunchCondition] = []
        for (index, condition) in conditions.enumerated() {
            let threshold: Double
            if let kept = condition.kept, kept.shown == condition.threshold, kept.units == units {
                threshold = kept.threshold
            } else if let shown = units.typedNumber(condition.threshold) {
                threshold = units.hunchThreshold(fromShown: shown, series: condition.series, measure: condition.measure)
            } else if units.holdsForeignSeparator(condition.threshold) {
                throw .separator(condition: index + 1, decimalSeparator: units.decimalSeparator)
            } else {
                throw .notANumber(condition: index + 1)
            }
            do throws(InvalidHunchCondition) {
                made.append(try HunchCondition(
                    series: condition.series,
                    measure: condition.measure,
                    direction: condition.direction,
                    threshold: threshold
                ))
            } catch {
                switch error {
                case .nonFiniteThreshold: throw .notANumber(condition: index + 1)
                case .negativeChange: throw .negativeChange(condition: index + 1)
                }
            }
        }
        do throws(InvalidHunch) {
            return try Hunch(id: id ?? UUID(), kinds: kinds, conditions: made)
        } catch {
            switch error {
            case .noConditions: throw .noConditions
            case .tooManyConditions: throw .tooManyConditions
            }
        }
    }
}

extension HunchDraft.Condition {
    /// A condition on `series`' `measure`, at or below, from the threshold it starts at in `units`.
    init(starting series: HunchCondition.Series, measure: HunchCondition.Measure, units: InsightUnits) {
        self.init(
            series: series,
            measure: measure,
            direction: .atOrBelow,
            threshold: units.thresholdDigits(units.startingThreshold(series: series, measure: measure), series: series)
        )
    }

    // The threshold starts again with a new series or measure: a pressure's number means nothing as a
    // humidity, nor a level as a change.
    /// The condition reading `series` instead, its threshold starting again in `units`.
    func picking(_ series: HunchCondition.Series, units: InsightUnits) -> Self {
        guard series != self.series else { return self }
        var picked = Self(starting: series, measure: measure, units: units)
        picked.direction = direction
        return picked
    }

    /// The condition reading `measure` instead, its threshold starting again in `units`.
    func picking(_ measure: HunchCondition.Measure, units: InsightUnits) -> Self {
        guard measure != self.measure else { return self }
        var picked = Self(starting: series, measure: measure, units: units)
        picked.direction = direction
        return picked
    }

    /// The condition with its threshold moved `steps` steps, from the threshold it starts at when
    /// the one typed isn't a number; a change's never below 0.
    func stepped(_ steps: Int, units: InsightUnits) -> Self {
        let step = units.thresholdStep(series: series, measure: measure)
        let current = units.typedNumber(threshold) ?? units.startingThreshold(series: series, measure: measure)
        // Onto the step's grid first, so a typed 29.62 steps to 29.65, not 29.67.
        let moved = ((current / step).rounded() + Double(steps)) * step
        var stepped = self
        stepped.threshold = units.thresholdDigits(measure == .level ? moved : max(0, moved), series: series)
        return stepped
    }
}

/// Why a draft isn't kept: a threshold that won't do, or what keeping it ran into.
enum HunchProblem: Error, Hashable {
    /// The threshold of the condition at this place, from 1, isn't a number.
    case notANumber(condition: Int)
    /// The threshold of the condition at this place, from 1, holds a grouping separator, or a
    /// decimal point where the locale writes decimals with another separator, the one given.
    case separator(condition: Int, decimalSeparator: String)
    /// The threshold of the change at this place, from 1, is below 0.
    case negativeChange(condition: Int)
    /// There is no condition.
    case noConditions
    /// There are more than ``Hunch/maximumConditionCount`` conditions.
    case tooManyConditions
    /// The store couldn't keep it.
    case notSaved
}
