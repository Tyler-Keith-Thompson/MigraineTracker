import Foundation
import MigrainePrediction
import PressureTrend
import WatchTransfer

/// The words and symbols the complications show and speak for one entry: the pressure trend, the
/// migraine risk, and how old the report is once it is old.
struct PressureWidgetLabel: Equatable {
    /// The trend's arrow, or `nil` when there is no trend to draw. It only decorates: the words say
    /// the same.
    let trendSymbolName: String?
    /// The trend in words: "Falling fast", "No trend yet", or "--" before any report.
    let trend: String
    /// The risk in words, "High risk", or `nil` when the report has none.
    let risk: String?
    /// How old the report is, "4 hours ago", once it is older than ``staleAge``; `nil` before.
    let age: String?
    /// The symbol in the middle of the circular and corner faces: a clock once the report is old,
    /// else the trend's arrow; `nil` when there is neither, and the face shows ``trend`` instead.
    let faceSymbolName: String?
    /// The short word under the circular face's symbol: the age, "4h", once the report is old, else
    /// the risk, "High"; `nil` when there is neither.
    let faceCaption: String?
    /// The one line the inline and corner faces show: "Falling · High risk", "Falling, 4 hours ago".
    let line: String
    /// Everything the faces show, as sentences for VoiceOver.
    let accessibilityLabel: String
}

extension PressureWidgetLabel {
    // The watch screen's threshold (WatchHomeFeature's WatchPressureLabel), repeated: the person reads
    // the same age on both, and a constant costs less than a module both import for it.
    /// How old a report may be before the complications say how old it is: three hours.
    static let staleAge: TimeInterval = 3 * 60 * 60

    /// The label for `entry`, its age written for `locale` in `calendar`.
    ///
    /// - Parameters:
    ///   - entry: What the complications show.
    ///   - locale: The language and region the words are written for.
    ///   - calendar: The calendar the age is counted in.
    init(_ entry: PressureWidgetEntry, locale: Locale, calendar: Calendar) {
        guard let report = entry.report else {
            trendSymbolName = nil
            trend = "--"
            risk = nil
            age = nil
            faceSymbolName = nil
            faceCaption = nil
            line = "--"
            accessibilityLabel = "No pressure from your iPhone yet"
            return
        }
        let age = entry.isStale ? Self.age(of: report, at: entry.date, locale: locale, calendar: calendar) : nil
        trendSymbolName = report.trend.symbolName
        trend = report.trend.title
        risk = report.risk.map { "\($0.title) risk" }
        self.age = age?.full
        faceSymbolName = age == nil ? report.trend.symbolName : "clock"
        faceCaption = age?.short ?? report.risk?.title
        line = if let age {
            "\(report.trend.title), \(age.full)"
        } else if let risk = report.risk {
            "\(report.trend.title) · \(risk.title) risk"
        } else {
            report.trend.title
        }
        let spokenTrend = report.trend == .unknown ? "No pressure trend yet" : "Pressure \(report.trend.title.lowercased())"
        let spokenAge = age.map { ", from \($0.full)" } ?? ""
        let spokenRisk = report.risk.map { "\($0.title) migraine risk for the next 24 hours" }
        accessibilityLabel = ["\(spokenTrend)\(spokenAge)", spokenRisk].compactMap { $0 }.joined(separator: ". ")
    }

    /// How old `report` is at `now`, in full, "4 hours ago", as the watch screen says it, and short,
    /// "4h", for the circular face.
    private static func age(of report: PressureReport, at now: Date, locale: Locale, calendar: Calendar) -> (full: String, short: String) {
        var calendar = calendar
        calendar.locale = locale
        let relative = RelativeDateTimeFormatter()
        relative.locale = locale
        relative.calendar = calendar
        relative.unitsStyle = .full
        relative.dateTimeStyle = .numeric
        let elapsed = DateComponentsFormatter()
        elapsed.calendar = calendar
        elapsed.unitsStyle = .abbreviated
        elapsed.allowedUnits = [.day, .hour]
        elapsed.maximumUnitCount = 1
        // A report is old only past three hours, so there is always at least one whole hour to write.
        let short = elapsed.string(from: report.timestamp, to: now) ?? ""
        return (relative.localizedString(for: report.timestamp, relativeTo: now), short)
    }
}

// The iPhone's home screen's and the watch screen's words and arrows (HomeFeature's
// PressureTendencyLabel, WatchHomeFeature's WatchPressureLabel), repeated: the person reads the same
// words everywhere, and a few lines cost less than a module for them.
extension PressureTendency.Trend {
    /// The SF Symbol drawn for this trend, or `nil` when it is unknown.
    fileprivate var symbolName: String? {
        switch self {
        case .rising: "arrow.up"
        case .steady: "arrow.right"
        case .falling: "arrow.down"
        case .fallingFast: "arrow.down.circle.fill"
        case .unknown: nil
        }
    }

    /// The trend in words.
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

extension RiskLevel {
    /// The level in one word, as the iPhone's home screen starts its title.
    fileprivate var title: String {
        switch self {
        case .low: "Low"
        case .moderate: "Moderate"
        case .high: "High"
        }
    }
}
