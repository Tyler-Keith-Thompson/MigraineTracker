import Foundation
import MigraineLog
import MigrainePrediction
import PressureTrend
import PressureUnits

// What the faces draw (PressureWidgetFeature's PressureWidgetLabel), as values rather than its words:
// that module builds on this one, and the words follow from these alone. A field a face starts to
// show joins them here.
/// What the watch's complications show and speak of a report while it is recent: the trend, the change
/// as they round and write it, and the risk with the name of the kind of pain it is for.
private struct ComplicationContents: Equatable {
    let trend: PressureTendency.Trend
    /// The change in the person's unit, or `nil` when the report has none. The unit shows only here, so
    /// a new unit changes nothing on a face without a change.
    let change: Measurement<UnitPressure>?
    let risk: RiskLevel?
    // Its name, as two kinds with one name (a headache, and another kind the person called "headache")
    // are spoken alike.
    /// The name of the kind the risk is for, which VoiceOver's sentence says, or `nil` without a risk.
    let riskKindName: String?

    init(_ report: PressureReport) {
        trend = report.trend
        change = report.threeHourChange.map(report.unit.roundedChange)
        risk = report.risk
        riskKindName = report.risk == nil ? nil : report.mainKind.name
    }

    // Measurement's own equality converts between units, so a change written in two units could be equal.
    static func == (first: Self, second: Self) -> Bool {
        first.trend == second.trend && first.risk == second.risk && first.riskKindName == second.riskKindName
            && first.change?.value == second.change?.value && first.change?.unit == second.change?.unit
    }
}

extension PressureReport {
    /// How old a report's weather may be before the watch's screen and complications say how old it is:
    /// three hours.
    package static let staleAge: TimeInterval = 3 * 60 * 60

    /// The SF Symbol the complications draw once a report's weather is older than ``staleAge``.
    package static let staleSymbolName = "clock"

    /// What the watch's screen and complications show in a figure's place before any report.
    package static let placeholder = "--"

    /// Whether the complications would show something else for this report than they do for `shown` at
    /// `now`: another trend, change, unit or risk, a risk for another kind of pain, or newer weather where
    /// they say how old it is.
    ///
    /// - Parameters:
    ///   - shown: The report the complications show, or `nil` when none is known to be shown.
    ///   - now: The time the complications are looked at.
    /// - Returns: `true` when they would change.
    package func changesComplications(showing shown: PressureReport?, at now: Date) -> Bool {
        guard let shown else { return true }
        if ComplicationContents(self) != ComplicationContents(shown) {
            return true
        }
        return now.timeIntervalSince(shown.timestamp) > Self.staleAge && timestamp > shown.timestamp
    }
}
