import Foundation
import MigrainePrediction
import PressureTrend
import PressureUnits
import WatchTransfer

// Made from the cases, symbols and thresholds the faces and the screen draw from, never a list of its
// own, so a new trend or level has a row, and a moved threshold its number, without touching this.
/// What each symbol on the watch's screen and complications means: the pressure's arrows, the risk's
/// symbols, then the clock of old weather and the "--" before any.
struct WatchLegend: Equatable {
    /// The arrows, under what they are about and over how long.
    let pressure: Group
    /// The risk's symbols, under what they are about and for how long.
    let risk: Group
    /// The clock, then the "--".
    let others: [Row]

    /// Rows under one heading.
    struct Group: Equatable {
        /// What the rows are about: "Pressure, last 3 hours".
        let title: String
        let rows: [Row]
    }

    /// One symbol and its meaning.
    struct Row: Equatable, Identifiable {
        let mark: Mark
        /// What the symbol means: "Pressure falling fast", "High risk".
        let title: String
        /// What separates it from the next: "Down about 0.06 inHg or more", or `nil` when the title says
        /// it all.
        let detail: String?
        /// The row as one sentence for VoiceOver, which doesn't hear the symbol: "Pressure falling fast:
        /// down about 0.06 inches of mercury or more".
        let accessibilityLabel: String

        var id: Mark { mark }
    }

    /// The legend with pressures in `unit`, written for `locale`.
    ///
    /// - Parameters:
    ///   - unit: The unit the person shows pressures in.
    ///   - locale: The language and region the numbers are written for.
    init(unit: PressureUnit, locale: Locale) {
        pressure = Group(
            title: "Pressure, last 3 hours",
            rows: PressureTendency.Trend.allCases.compactMap { Row($0, unit: unit, locale: locale) }
        )
        risk = Group(title: "Risk, next 24 hours", rows: RiskLevel.allCases.map { Row($0, locale: locale) })
        let hours = Int(PressureReport.staleAge / 3_600)
        others = [
            Row(mark: .staleWeather, title: "The weather is over \(hours) hours old"),
            Row(mark: .noReport, title: "Nothing from your iPhone yet")
        ]
    }
}

extension WatchLegend.Row {
    /// What is drawn, in its color.
    enum Mark: Hashable {
        case trend(PressureTendency.Trend)
        case risk(RiskLevel)
        case staleWeather
        case noReport
    }
}

extension WatchLegend.Row.Mark {
    /// The SF Symbol drawn, or `nil` for the mark that is text, "--".
    var symbolName: String? {
        switch self {
        case .trend(let trend): trend.symbolName
        case .risk(let level): level.symbolName
        case .staleWeather: PressureReport.staleSymbolName
        case .noReport: nil
        }
    }
}

extension WatchLegend.Row {
    fileprivate init(mark: Mark, title: String) {
        self.init(mark: mark, title: title, detail: nil, accessibilityLabel: title)
    }

    // The unknown trend has no symbol to explain: the screen says it in words.
    /// The row of `trend`, or `nil` for the unknown one.
    fileprivate init?(_ trend: PressureTendency.Trend, unit: PressureUnit, locale: Locale) {
        let move = PressureSize(PressureTendency.Trend.smallestMove, unit: unit, locale: locale)
        let fast = PressureSize(PressureTendency.Trend.fastFall, unit: unit, locale: locale)
        // "About", as the thresholds are whole hectopascals, which inches of mercury round.
        let detail: (String, String)
        switch trend {
        case .rising: detail = ("Up about \(move.written) or more", "up about \(move.spoken) or more")
        case .steady: detail = ("Moved less than about \(move.written)", "moved less than about \(move.spoken)")
        case .falling: detail = ("Down about \(move.digits) to \(fast.written)", "down about \(move.digits) to \(fast.spoken)")
        case .fallingFast: detail = ("Down about \(fast.written) or more", "down about \(fast.spoken) or more")
        case .unknown: return nil
        }
        self.init(mark: .trend(trend), title: trend.phrase, detail: detail.0, accessibilityLabel: "\(trend.phrase): \(detail.1)")
    }

    fileprivate init(_ level: RiskLevel, locale: Locale) {
        let style = FloatingPointFormatStyle<Double>.number.locale(locale)
        let moderate = RiskLevel.moderateFromOddsRatio.formatted(style)
        let high = RiskLevel.highFromOddsRatio.formatted(style)
        let title = "\(level.word) risk"
        let detail: (String, String) = switch level {
        case .low: ("Less than \(moderate) times your usual odds", "less than \(moderate) times your usual odds")
        case .moderate: ("\(moderate) to \(high) times your usual odds", "\(moderate) to \(high) times your usual odds")
        case .high: ("\(high) times your usual odds or more", "\(high) times your usual odds or more")
        }
        self.init(mark: .risk(level), title: title, detail: detail.0, accessibilityLabel: "\(title): \(detail.1)")
    }
}

/// A size of change in the person's unit, without a sign or trailing zeros: "0.03 inHg", "1 hPa".
private struct PressureSize {
    let digits: String
    /// The digits and the unit's symbol.
    let written: String
    /// The digits and the unit in words.
    let spoken: String

    init(_ size: Measurement<UnitPressure>, unit: PressureUnit, locale: Locale) {
        let rounded = unit.roundedChange(size)
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0 ... unit.changeFractionLength)).locale(locale)
        digits = rounded.value.formatted(number)
        written = "\(digits) \(rounded.unit.symbol)"
        spoken = rounded.formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: number).locale(locale))
    }
}
