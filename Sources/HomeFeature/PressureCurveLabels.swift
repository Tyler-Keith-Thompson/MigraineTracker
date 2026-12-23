import Foundation
import PressureTrend
import PressureUnits

// Three marks and no axes: where the day starts, where now is, and the forecast's turn, which is
// what a person reads the curve for. Each goes where the line isn't: the turn's under a low or over
// a high, which the line only touches; now's beside its dot on the side the line leaves empty, after
// it and away from where the forecast heads, or before it and away from where the day came from
// when there is no forecast. So a low with now's over the line, a high with now's under it, never
// meet. Rejected: an axis of times and pressures, which makes a glance into
// a reading of values, the history's job.
/// The words on Home's large curve in a regular width: the start of its day at the leading edge,
/// "Now" at the newest weather reading, and the forecast's low or high ahead with its pressure in
/// the person's unit and its time.
struct PressureCurveLabels: Equatable {
    /// The marks, the start first.
    let marks: [CurveMark]

    /// The marks for `sparkline`, with the turn of `outlook` when there is one, its pressure in `unit`
    /// and its times written for `locale`, `calendar` and `timeZone`.
    ///
    /// - Parameters:
    ///   - sparkline: The day the curve draws.
    ///   - outlook: What the forecast says of the day ahead, or `nil` when it says nothing.
    ///   - unit: The unit the turn's pressure is written in.
    ///   - locale: The language and region the numbers and times are written for.
    ///   - calendar: The calendar the times are read in.
    ///   - timeZone: The time zone the times are shown in.
    @MainActor
    init(
        _ sparkline: PressureSparkline,
        outlook: PressureOutlook?,
        in unit: PressureUnit,
        locale: Locale,
        calendar: Calendar,
        timeZone: TimeZone
    ) {
        let words = Words(unit: unit, locale: locale, calendar: calendar, timeZone: timeZone)
        // The weekday with the time rather than "yesterday": the curve's day is the reading's, and
        // its start falls on the day before the reading's, which needn't be the day before now's.
        let start = sparkline.xDomain.lowerBound.formatted(words.weekdayAndTime)
        let latest = sparkline.latest
        let turn: CurveMark? = switch outlook {
        case .falling(let change): words.turn("Low", by: -change.size.converted(to: .hectopascals).value, at: change.time, from: latest)
        case .rising(let change): words.turn("High", by: change.size.converted(to: .hectopascals).value, at: change.time, from: latest)
        case .steady, nil: nil
        }
        let side: CurveMark.Side = sparkline.forecast.isEmpty ? .leading : .trailing
        let now = CurveMark(text: "Now", placement: .at(latest, Self.nowEdge(sparkline, outlook: outlook), side))
        marks = [CurveMark(text: start, placement: .start), now] + (turn.map { [$0] } ?? [])
    }

    /// The side of the line now's mark goes on: away from a rise ahead, else over the line, or with
    /// no forecast drawn, away from where the day came from.
    @MainActor
    private static func nowEdge(_ sparkline: PressureSparkline, outlook: PressureOutlook?) -> CurveMark.Edge {
        guard sparkline.forecast.isEmpty else {
            if case .rising = outlook { return .below }
            return .above
        }
        let before = sparkline.recorded.dropLast().last
        return (before?.pressure ?? sparkline.latest.pressure) > sparkline.latest.pressure ? .below : .above
    }
}

/// How the marks write a pressure and a time.
private struct Words {
    let unit: PressureUnit
    let locale: Locale
    let calendar: Calendar
    let timeZone: TimeZone

    var weekdayAndTime: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).weekday(.abbreviated).hour().minute()
    }

    /// The mark of the forecast's turn, `change` hectopascals from `latest` at `time`, named `name`:
    /// "Low 29.72 inHg at 3:42 AM", under its point for a fall and over it for a rise.
    func turn(_ name: String, by change: Double, at time: Date, from latest: PressureSparkline.Point) -> CurveMark {
        let pressure = latest.pressure + change
        let written = Measurement(value: pressure, unit: UnitPressure.hectopascals).formatted(.pressure(in: unit).locale(locale))
        let hour = time.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone))
        let point = PressureSparkline.Point(time: time, pressure: pressure)
        return CurveMark(
            text: "\(name) \(written.digits) \(written.symbol) at \(hour)",
            placement: .at(point, change < 0 ? .below : .above, .centered)
        )
    }
}
