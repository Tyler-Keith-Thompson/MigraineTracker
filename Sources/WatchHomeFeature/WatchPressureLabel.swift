import BarometerService
import Foundation
import PressureTrend
import PressureUnits
import WatchTransfer

/// The words the watch's screen shows and speaks for the pressure: the figure, where it came from and
/// when, the trend, when the iPhone sent it, and the watch barometer's reading under it.
struct WatchPressureLabel: Equatable {
    /// The figure: the pressure's digits rounded for its unit, "30.06", or "--" before any pressure.
    let figure: String
    /// The unit's symbol, "inHg", or nil before any pressure.
    let unit: String?
    /// Where the figure came from, and when: "Sea level at 3:00 PM", "Weather from 4 hours ago",
    /// "By your watch's barometer", "Not read yet".
    let caption: String
    /// The figure, its source and its time as one sentence for VoiceOver.
    let accessibilityLabel: String
    /// The trend, or nil when the screen shows none.
    let trend: Trend?
    /// When the iPhone sent the figure, apart from when its weather was: "Sent by your iPhone at 6:58
    /// PM", "Sent by your iPhone 2 hours ago", or nil when there is no report or it doesn't say. It is
    /// VoiceOver's sentence as it is.
    let sent: String?
    /// The line under it: the watch barometer's reading under the iPhone's, or what the figure waits
    /// for; nil when there is nothing to say.
    let note: Note?

    /// The trend's arrow, words and change, and the same as one sentence for VoiceOver.
    struct Trend: Equatable {
        /// The SF Symbol drawn beside the words, or nil when the trend is unknown. It only decorates.
        let symbolName: String?
        /// The trend in words: "Falling fast", "No trend yet".
        let title: String
        /// The change over three hours, "-2.4 hPa in 3 hours", or nil when it isn't known.
        let change: String?
        /// The trend and the change as one sentence: "Pressure falling fast, -2.4 hectopascals in 3 hours".
        let accessibilityLabel: String
    }

    /// A line under the figure and what VoiceOver says for it.
    struct Note: Equatable {
        /// The line: "Here, by your watch: 24.91 inHg".
        let text: String
        /// What VoiceOver says: "Here, by your watch's barometer, 24.91 inches of mercury".
        let accessibilityLabel: String
    }
}

extension WatchPressureLabel {
    // Weather readings come by the hour and the iPhone fills them every 15 minutes while it is open,
    // so a report up to three hours old is the weather as the iPhone last saw it; older, the screen
    // says how old, as a front can arrive within that time.
    /// How old a report may be before the screen says how old it is: three hours.
    static let staleAge = PressureReport.staleAge

    /// How long ago the iPhone may have sent a report before the screen says how long rather than when:
    /// an hour.
    static let sentTimeAge: TimeInterval = 60 * 60

    /// The label for the screen in `state`, its numbers and times written for `locale`, `calendar`
    /// and `timeZone`.
    ///
    /// - Parameters:
    ///   - state: What the screen shows.
    ///   - locale: The language and region the numbers and times are written for.
    ///   - calendar: The calendar times are read in.
    ///   - timeZone: The time zone times are shown in.
    init(_ state: WatchHomeView.ViewState, locale: Locale, calendar: Calendar, timeZone: TimeZone) {
        switch state {
        case .waiting:
            figure = "--"
            unit = nil
            caption = "Not read yet"
            accessibilityLabel = "Pressure not read yet"
            trend = nil
            sent = nil
            note = nil
        case .barometer(let reading):
            // Until the iPhone sends its first report, the unit is the one the iPhone shows until the
            // person picks another.
            let pressure = reading.pressure.formatted(.pressure(in: .inchesOfMercury).locale(locale))
            figure = pressure.digits
            unit = pressure.symbol
            caption = "By your watch's barometer"
            accessibilityLabel = "Air pressure \(pressure.spoken), by your watch's barometer"
            trend = nil
            sent = nil
            note = Note(
                text: "Sea-level pressure shows once your iPhone sends it.",
                accessibilityLabel: "Sea-level pressure shows once your iPhone sends it."
            )
        case .report(let report, let barometer, let now):
            let pressure = report.pressure.formatted(.pressure(in: report.unit).locale(locale))
            let words = TimeWords(now: now, locale: locale, calendar: calendar, timeZone: timeZone)
            // The age is the weather's, and says so, as the line under it says when the iPhone sent it.
            let isStale = now.timeIntervalSince(report.timestamp) > Self.staleAge
            let weatherAge = "from \(words.age(of: report.timestamp))"
            let weatherTime = "at \(words.time(of: report.timestamp))"
            figure = pressure.digits
            unit = pressure.symbol
            caption = isStale ? "Weather \(weatherAge)" : "Sea level \(weatherTime)"
            accessibilityLabel = "Sea-level pressure \(pressure.spoken), \(isStale ? "weather \(weatherAge)" : weatherTime)"
            trend = Trend(report, locale: locale)
            sent = report.sentAt.map { sentAt in
                let isOld = now.timeIntervalSince(sentAt) > Self.sentTimeAge
                return "Sent by your iPhone \(isOld ? words.age(of: sentAt) : "at \(words.time(of: sentAt))")"
            }
            note = barometer.map { reading in
                let local = reading.pressure.formatted(.pressure(in: report.unit).locale(locale))
                return Note(
                    text: "Here, by your watch: \(local.digits) \(local.symbol)",
                    accessibilityLabel: "Here, by your watch's barometer, \(local.spoken)"
                )
            }
        }
    }
}

/// Moments written as the screen shows them, in the person's locale, calendar and time zone.
private struct TimeWords {
    /// The time ages are counted to.
    let now: Date
    let locale: Locale
    let calendar: Calendar
    let timeZone: TimeZone

    /// The time of day of `date`: "3:00 PM".
    func time(of date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone))
    }

    /// How long before ``now`` `date` was: "4 hours ago".
    func age(of date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .numeric
        return formatter.localizedString(for: date, relativeTo: now)
    }
}

extension WatchPressureLabel.Trend {
    /// The trend `report` gives, its change written in the report's unit for `locale`.
    fileprivate init(_ report: PressureReport, locale: Locale) {
        let change = report.threeHourChange.map { PressureChangeFormatStyle(unit: report.unit, locale: locale).format($0) }
        let spokenTrend = report.trend == .unknown ? "No pressure trend yet" : "Pressure \(report.trend.title.lowercased())"
        symbolName = report.trend.symbolName
        title = report.trend.title
        self.change = change.map { "\($0.digits) \($0.symbol) in 3 hours" }
        accessibilityLabel = ([spokenTrend] + [change.map { "\($0.spoken) in 3 hours" }].compactMap { $0 }).joined(separator: ", ")
    }
}

// The iPhone's home screen's words and arrows (HomeFeature's PressureTendencyLabel), repeated: that
// module builds for iOS alone, and a few lines cost less than a module for them. The person reads the
// same words on both.
extension PressureTendency.Trend {
    /// The SF Symbol drawn for this trend, as the iPhone's home screen draws it, or nil when it is
    /// unknown.
    fileprivate var symbolName: String? {
        switch self {
        case .rising: "arrow.up"
        case .steady: "arrow.right"
        case .falling: "arrow.down"
        case .fallingFast: "arrow.down.circle.fill"
        case .unknown: nil
        }
    }

    /// The trend in words, as the iPhone's home screen says it.
    fileprivate var title: String {
        switch self {
        case .rising: "Rising"
        case .steady: "Steady"
        case .falling: "Falling"
        case .fallingFast: "Falling fast"
        case .unknown: "No trend yet"
        }
    }
}
