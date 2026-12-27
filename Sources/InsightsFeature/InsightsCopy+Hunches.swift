// The words of the hunches: a few short lines a card, numbers first, in the person's units, each
// with a spoken twin where signs and symbols would read badly. A hunch is the person's own rule, so
// the words say how it held, never that it explains anything.

import Foundation
import Hunches
import InsightsModule
import MigraineLog

extension InsightsCopy {
    static let hunchesHeading = "Your hunches"
    static let hunchesIntro = "Write a rule you suspect, and Headfront counts it against your history."
    static let hunchesUnreadable = "Your hunches can't be shown right now."
    static let checkAHunch = "Check a hunch"
    static let checkAHunchHint = "Opens a form to write a rule about the weather."
    static let changeAHunch = "Change this hunch"
    static let addCondition = "Add a condition"
    static let removeCondition = "Remove"
    static let saveHunch = "Save"
    static let cancelHunch = "Cancel"
    static let seriesHeading = "What"
    static let measureHeading = "Its level, or its change over"
    static let directionHeading = "Which way"
    static let thresholdHeading = "How much"
    static let thresholdPrompt = "A number"
    static let lowerThreshold = "Lower"
    static let raiseThreshold = "Raise"
    static let editHunch = "Edit"
    static let deleteHunch = "Delete"
    static let deleteHunchQuestion = "Delete this hunch?"
    static let deleteHunchConfirm = "Delete it"
    static let keepHunch = "Keep it"
    static let hunchKept = "Hunch saved"
    static let hunchKeptOutOfDate = "Hunch saved, but the insights here are out of date. Come back to this tab to update them."
    static let hunchRemoved = "Hunch deleted"
    static let hunchRemovedOutOfDate = "Hunch deleted, but the insights here are out of date. Come back to this tab to update them."
    static let hunchGone = "Deleted. This card goes once the insights update."
    static let hunchNotRemoved = "That wasn't deleted. Try again."
    static let hunchAlertTitle = "Tell me when a hunch holds"

    /// The heading of the builder: "Check a hunch", or "Change this hunch" for one kept.
    static func builderHeading(changing: Bool) -> String {
        changing ? changeAHunch : checkAHunch
    }

    /// Which kinds a hunch is about: "About your migraines", "About every kind of pain".
    static func about(_ kinds: PainKindFilter) -> String {
        switch kinds {
        case .all: "About every kind of pain"
        case .only(let category): "About your \(category.kind.plural)"
        }
    }

    /// The heading of the condition at `place`, from 1: "Condition 2".
    static func conditionHeading(_ place: Int) -> String {
        "Condition \(place)"
    }

    /// The name of the button that picks `series`: "Pressure", "Air quality".
    static func seriesTitle(_ series: HunchCondition.Series) -> String {
        switch series {
        case .weatherPressure: "Pressure"
        case .barometer: "Barometer"
        case .temperature: "Temperature"
        case .relativeHumidity: "Humidity"
        case .usAirQualityIndex: "Air quality"
        }
    }

    /// What picking `series` reads, as VoiceOver says after its name.
    static func seriesHint(_ series: HunchCondition.Series) -> String {
        switch series {
        case .weatherPressure: "The weather's pressure at sea level"
        case .barometer: "The pressure your phone's barometer read"
        case .temperature: "The weather's temperature"
        case .relativeHumidity: "The weather's relative humidity"
        case .usAirQualityIndex: "The US Air Quality Index"
        }
    }

    /// The name of the button that picks `measure`: "Level", "3-hour change".
    static func measureTitle(_ measure: HunchCondition.Measure) -> String {
        guard let hours = measure.hours else { return "Level" }
        return "\(hours)-hour change"
    }

    /// The name of the button that picks `direction` for `measure`: "At or below", "Falling".
    static func directionTitle(_ direction: HunchCondition.Direction, measure: HunchCondition.Measure) -> String {
        switch (direction, measure == .level) {
        case (.atOrBelow, true): "At or below"
        case (.atOrAbove, true): "At or above"
        case (.atOrBelow, false): "Falling"
        case (.atOrAbove, false): "Rising"
        }
    }

    /// The label VoiceOver reads for the threshold field of the condition at `place`: "Condition 1
    /// threshold, in inches of mercury".
    static func thresholdLabel(_ place: Int, unit: String) -> String {
        unit.isEmpty ? "Condition \(place) threshold" : "Condition \(place) threshold, in \(unit)"
    }

    /// Why a hunch wasn't kept, in words.
    static func problem(_ problem: HunchProblem) -> String {
        switch problem {
        case .notANumber(let place): "Condition \(place) needs a number."
        case .separator(let place, let decimal):
            "Condition \(place) needs a number with no thousands separator and “\(decimal)” before any decimals, "
                + "as in 1013 or 29\(decimal)6."
        case .negativeChange(let place): "Condition \(place): type how much it changes, and pick Falling or Rising for which way."
        case .noConditions: "A hunch needs a condition."
        case .tooManyConditions: "A hunch holds 3 conditions at most."
        case .notSaved: "That wasn't saved. Try again."
        }
    }

    // InsightsCopy's own words for a condition; the risk service writes the same in its notification
    // (HunchWords), which this module can't share with: neither imports the other.
    /// A hunch's conditions in short words, the first capitalized: "Pressure 29.6 inHg or lower ·
    /// temperature down 20 °F over 24 h · humidity up 20 pts over 24 h", spoken "Pressure 29.6
    /// inches of mercury or lower, temperature down 20 degrees Fahrenheit over 24 hours, …".
    static func conditions(of hunch: Hunch, units: InsightUnits) -> CardLine {
        let items = hunch.conditions.map { condition(of: $0, units: units) }
        let text = items.map(\.text).joined(separator: " · ")
        let spoken = items.map(\.spoken).joined(separator: ", ")
        return CardLine(text: text.prefix(1).uppercased() + text.dropFirst(), spoken: spoken.prefix(1).uppercased() + spoken.dropFirst())
    }

    /// One condition: "pressure 29.6 inHg or lower", "temperature down 20 °F over 24 h".
    private static func condition(of condition: HunchCondition, units: InsightUnits) -> CardLine {
        let name = switch condition.series {
        case .weatherPressure: "pressure"
        case .barometer: "barometer"
        case .temperature: "temperature"
        case .relativeHumidity: "humidity"
        case .usAirQualityIndex: "air quality index"
        }
        let digits = units.thresholdDigits(
            units.shownThreshold(condition.threshold, series: condition.series, measure: condition.measure),
            series: condition.series
        )
        let symbol = units.thresholdSymbol(series: condition.series, measure: condition.measure)
        let spokenUnit = units.spokenThresholdUnit(series: condition.series, measure: condition.measure)
        // A no-break space between a number and its unit, so a line never ends between them.
        let size = symbol.isEmpty ? digits : symbol == "%" ? digits + symbol : "\(digits)\u{00A0}\(symbol)"
        let spokenSize = spokenUnit.isEmpty ? digits : "\(digits) \(spokenUnit)"
        guard let hours = condition.measure.hours else {
            let side = condition.direction == .atOrBelow ? "or lower" : "or higher"
            return CardLine(text: "\(name) \(size) \(side)", spoken: "\(name) \(spokenSize) \(side)")
        }
        let way = condition.direction == .atOrBelow ? "down" : "up"
        return CardLine(text: "\(name) \(way) \(size) over \(hours)\u{00A0}h", spoken: "\(name) \(way) \(spokenSize) over \(hours) hours")
    }

    /// Before how many of the `episodes` of `kinds` it held, `held`, and on how many of the ordinary
    /// days `days` counts: "Held before 1 of your 2 migraines; on 0 of 30 ordinary days."; "No
    /// migraines with these readings to check it against yet." before any with the weather at its
    /// hour and one of the hunch's readings around it.
    static func held(_ held: Int, of episodes: Int, ordinaryDays days: BaseRate?, kinds: PainKindFilter) -> String {
        guard episodes > 0 else { return "No \(kinds.entriesWord) with these readings to check it against yet." }
        let before = episodes == 1
            ? (held == 1 ? "Held before your \(kinds.counted(1))" : "Didn't hold before your \(kinds.counted(1))")
            : "Held before \(held) of your \(kinds.counted(episodes))"
        guard let days else { return before + "." }
        return "\(before); on \(days.exposedOrdinaryDays) of \(days.ordinaryDays) ordinary days."
    }

    /// When it last held in the history, `held`: "Last held Dec 19, 9 PM", or "Hasn't held yet".
    static func lastHeld(_ held: Date?, units: InsightUnits) -> String {
        guard let held else { return "Hasn't held yet" }
        return "Last held \(units.day(held)), \(units.clockHour(held))"
    }

    /// When the forecast says it holds next, `next`: "Forecast: holds Dec 23, 4 AM", "Not in the
    /// forecast", or "Forecast: not available" when it couldn't be read.
    static func forecast(_ next: Date?, forecastRead: Bool, units: InsightUnits) -> String {
        guard forecastRead else { return "Forecast: not available" }
        guard let next else { return "Not in the forecast" }
        return "Forecast: holds \(units.day(next)), \(units.clockHour(next))"
    }

    /// How sure it is that the hunch held more before episodes than on their control days: "How
    /// sure: too early to tell".
    static func hunchCertainty(_ certainty: Certainty) -> String {
        switch certainty {
        case .tooEarlyToTell: "How sure: too early to tell"
        case .earlySign: "How sure: early sign"
        case .someEvidence: "How sure: some evidence"
        case .strongPattern: "How sure: strong pattern"
        }
    }

    /// Where the hunch notification's switch stands, in words, naming the device whose Settings
    /// allow notifications.
    static func hunchAlertWords(_ step: HunchAlertStep, deviceName: String) -> String {
        switch step {
        case .off: "Off."
        case .asking: "Asking to send notifications…"
        case .on: "On. Once a day at most for each hunch, when it holds now or in the next 12 hours."
        case .refused: "On, but notifications are off for Headfront. Turn them on in your \(deviceName)'s Settings."
        }
    }
}

extension PainKindFilter {
    /// The entries a hunch about these kinds counts, uncounted: "migraines", or "entries" for every
    /// kind.
    fileprivate var entriesWord: String {
        switch self {
        case .all: "entries"
        case .only(let category): category.kind.plural
        }
    }

    /// `count` entries a hunch about these kinds counts: "2 migraines", or "2 entries" for every kind.
    fileprivate func counted(_ count: Int) -> String {
        switch self {
        case .all: count == 1 ? "1 entry" : "\(count) entries"
        case .only(let category): category.kind.counted(count)
        }
    }
}
