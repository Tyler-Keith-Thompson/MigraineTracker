// The lines of each episode's card, beside InsightsCopy+WeatherAround.swift, the summary above
// them: a few short lines, each a label and figures, with a spoken twin for VoiceOver.

import Foundation
import InsightsModule
import PressureUnits

extension InsightsCopy {
    /// What VoiceOver says tapping a closed episode's card does.
    static let episodeOpenHint = "Shows the next day and how rare the change was."
    /// What VoiceOver says tapping an open episode's card does.
    static let episodeCloseHint = "Hides the next day and how rare the change was."

    /// The heading of one episode's card: "Dec 19, logged 10:10 PM".
    static func episodeHeading(_ start: Date, units: InsightUnits) -> String {
        "\(units.day(start)), logged \(units.time(start))"
    }

    /// The pressure at an episode's logged hour and which way it went around it: "Pressure 29.93
    /// inHg, falling".
    static func pressureLine(_ weather: EpisodeWeather, units: InsightUnits) -> CardLine {
        let trend = weather.around.first { $0.quantity == .pressure }.map { change in
            change.isSteady ? ", steady" : change.change < 0 ? ", falling" : ", rising"
        } ?? ""
        return CardLine(
            text: "Pressure \(units.pressureLevel(weather.pressure))\(trend)",
            spoken: "Pressure \(units.spokenPressureLevel(weather.pressure))\(trend)"
        )
    }

    /// Each part of the weather's largest change over its span up to 8 hours after the logged hour:
    /// "Around it: pressure −0.16 inHg (12 h) · temperature −20 °F (6 h) · humidity +30 pts (6 h)";
    /// `nil` when the history holds none.
    static func aroundLine(_ weather: EpisodeWeather, units: InsightUnits) -> CardLine? {
        guard !weather.around.isEmpty else { return nil }
        let items = weather.around.map { item($0, units: units) }
        return CardLine(
            text: "Around it: " + items.map(\.text).joined(separator: " · "),
            spoken: "Around it: " + items.map(\.spoken).joined(separator: ", ")
        )
    }

    /// Where the pressure bottomed out in the day after the logged hour: "Next day: low 29.66 inHg
    /// 15 h later, the week's lowest"; "Next day: not in yet" before the history reaches it.
    static func nextDayLine(_ weather: EpisodeWeather, units: InsightUnits) -> CardLine {
        guard let low = low(weather.low, units: units) else {
            return CardLine(text: "Next day: not in yet", spoken: "Next day: not in yet")
        }
        return CardLine(text: "Next day: " + low.text, spoken: "Next day: " + low.spoken)
    }

    /// One change on a card: "temperature −20 °F (6 h)", spoken "temperature minus 20 degrees
    /// Fahrenheit over 6 hours"; "humidity steady (6 h)" under its smallest notable change.
    private static func item(_ change: QuantityChange, units: InsightUnits) -> CardLine {
        let name = change.quantity.name
        guard !change.isSteady else {
            return CardLine(text: "\(name) steady (\(change.hours) h)", spoken: "\(name) steady over \(change.hours) hours")
        }
        let sign = change.change < 0 ? "−" : "+"
        let spokenSign = change.change < 0 ? "minus" : "plus"
        let size = abs(change.change)
        let (text, spoken) = switch change.quantity {
        case .pressure: (units.pressure(size), units.spokenPressure(size))
        case .temperature: (units.temperatureChange(size, fractionLength: 0), units.spokenTemperatureChange(size))
        case .humidity: ("\(units.number(size, fractionLength: 0)) pts", units.humidityChange(size))
        }
        return CardLine(
            text: "\(name) \(sign)\(text) (\(change.hours) h)",
            spoken: "\(name) \(spokenSign) \(spoken) over \(change.hours) hours"
        )
    }

    /// Where the pressure bottomed out in the day after: "low 29.66 inHg 15 h later, the week's
    /// lowest", "low so far 29.80 inHg 5 h later", "no lower"; `nil` before the history reaches any
    /// of it.
    private static func low(_ low: LowAhead?, units: InsightUnits) -> CardLine? {
        guard let low else { return nil }
        guard low.keptFalling else {
            let words = low.isComplete ? "no lower" : "no lower so far"
            return CardLine(text: words, spoken: words)
        }
        let soFar = low.isSettled ? "" : " so far"
        let standing = !low.isSettled ? "" : low.isLowestOfWeek ? ", the week's lowest" : low.isBelowTenthPercentile ? ", one of your lowest" : ""
        let hours = low.hoursToLow == 1 ? "hour" : "hours"
        return CardLine(
            text: "low\(soFar) \(units.pressureLevel(low.lowLevel)) \(low.hoursToLow) h later\(standing)",
            spoken: "low\(soFar) \(units.spokenPressureLevel(low.lowLevel)) \(low.hoursToLow) \(hours) later\(standing)"
        )
    }

    // One a card, the rarest: a line for each change rare at the hour would put the card's figures
    // back into sentences.
    /// How seldom ordinary days at the episode's hour changed as much as its rarest change: "Only
    /// about 1 in 9 of your ordinary nights saw the temperature drop this far.", "None of your 40
    /// ordinary evenings saw the pressure fall this far."; `nil` when none was rare.
    static func rarityLine(_ weather: EpisodeWeather, units: InsightUnits) -> String? {
        guard let rarest = weather.rarest, let rate = rarest.rate else { return nil }
        let part = partOfDay(units.hourOfDay(weather.start))
        let falls = rarest.change < 0
        let what = switch rarest.quantity {
        case .pressure: falls ? "the pressure fall" : "the pressure rise"
        case .temperature: falls ? "the temperature drop" : "the temperature rise"
        case .humidity: falls ? "the humidity fall" : "the humidity rise"
        }
        let who = if rate.exposedOrdinaryDays == 0 {
            "None of your \(rate.ordinaryDays) ordinary \(part)"
        } else if rate.proportion < 1.0 / 50 {
            "Almost none of your ordinary \(part)"
        } else {
            "Only about 1 in \(Int((1 / rate.proportion).rounded())) of your ordinary \(part)"
        }
        return "\(who) saw \(what) this far."
    }
}

extension InsightUnits {
    /// A pressure change of `hectopascals` as VoiceOver says it: "0.16 inches of mercury".
    fileprivate func spokenPressure(_ hectopascals: Double) -> String {
        let converted = Measurement(value: hectopascals, unit: UnitPressure.hectopascals).converted(to: pressureUnit.dimension)
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0 ... pressureUnit.changeFractionLength)).locale(locale)
        return converted.formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: number).locale(locale))
    }

    /// A pressure of `hectopascals` as VoiceOver says it: "29.66 inches of mercury".
    fileprivate func spokenPressureLevel(_ hectopascals: Double) -> String {
        Measurement(value: hectopascals, unit: UnitPressure.hectopascals)
            .formatted(PressureFormatStyle(unit: pressureUnit, locale: locale))
            .spoken
    }

    /// A temperature change of `celsius` degrees as VoiceOver says it: "22 degrees Fahrenheit".
    fileprivate func spokenTemperatureChange(_ celsius: Double) -> String {
        switch temperatureUnit {
        case .celsius: "\(number(celsius, fractionLength: 0)) degrees Celsius"
        case .fahrenheit: "\(number(celsius * 9 / 5, fractionLength: 0)) degrees Fahrenheit"
        }
    }
}
