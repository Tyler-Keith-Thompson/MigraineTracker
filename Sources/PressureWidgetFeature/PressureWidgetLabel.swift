import Foundation
import MigraineLog
import MigrainePrediction
import PressureTrend
import PressureUnits
import WatchTransfer

// The report carries the pressure, its three-hour change, the trend and the risk, and no series, so
// the rectangular face draws the trend's arrow and change rather than a curve of the day: the watch
// protocol (WatchTransfer) stays as it is.
/// The words and symbols the complications show and speak for one entry: the pressure trend and its
/// change, the migraine risk, and how old the report is once it is old.
struct PressureWidgetLabel: Equatable {
    /// How much a trend or a risk asks of the person's attention, which colors its symbol as the
    /// iPhone's home screen does.
    enum Tone: Equatable {
        /// Rising or steady, or a low risk, in the front blue.
        case calm
        /// Falling, or a moderate risk, in amber.
        case notable
        /// Falling fast, or a high risk, in the signal red.
        case strong
    }

    /// The trend's arrow, or `nil` when there is no trend to draw. It only decorates: the words say
    /// the same.
    let trendSymbolName: String?
    /// How the trend's arrow is colored.
    let tone: Tone
    /// The trend in words that name the pressure: "Pressure falling fast", "No pressure trend yet", or
    /// "--" before any report.
    let trend: String
    /// The change over three hours in the report's unit, "-2.4 hPa in 3 h", or `nil` when the report
    /// has none.
    let change: String?
    /// The risk in words, "High risk", or `nil` when the report has none.
    let risk: String?
    /// The risk's level, which picks its symbol and color, or `nil` when the report has none.
    let riskLevel: RiskLevel?
    /// How old the report is, "4 hours ago", once it is older than ``staleAge``; `nil` before.
    let age: String?
    /// The circular face's symbol, of the one thing it shows: a clock once the report is old, else the
    /// risk's, else the trend's arrow; `nil` when there is none.
    let faceSymbolName: String?
    /// How the circular face's symbol is colored while the report is recent.
    let faceTone: Tone
    /// The words under the circular face's symbol, which name what it is of: the age, "4h", once the
    /// report is old, else "High risk" or "Moderate", else "Pressure" under the arrow or "No trend yet";
    /// `nil` before any report, when the face shows ``trend``'s "--".
    let faceCaption: String?
    /// The line curved beside the corner face, which names its symbol, the circular face's, in each wording
    /// it may take, the longest first: "4 hours ago", "High risk", "No trend yet" or "--" alone, or
    /// "Pressure falling", "Pressure down" and "Pressure". The face shows the first that fits.
    let cornerLines: [String]
    /// The one line the inline face shows: "Pressure ↘ · High risk", "Pressure ↘ · 4 hours ago",
    /// "Pressure falling" for a report without a risk.
    let line: String
    /// Everything the faces show, as sentences for VoiceOver.
    let accessibilityLabel: String
}

extension PressureWidgetLabel {
    // The watch screen's threshold too, and the one the iPhone decides by when a face needs a newer
    // report.
    /// How old a report may be before the complications say how old it is: three hours.
    static let staleAge = PressureReport.staleAge

    /// The label for `entry`, its age written for `locale` in `calendar`.
    ///
    /// - Parameters:
    ///   - entry: What the complications show.
    ///   - locale: The language and region the words are written for.
    ///   - calendar: The calendar the age is counted in.
    init(_ entry: PressureWidgetEntry, locale: Locale, calendar: Calendar) {
        guard let report = entry.report else {
            trendSymbolName = nil
            tone = .calm
            trend = PressureReport.placeholder
            change = nil
            risk = nil
            riskLevel = nil
            age = nil
            faceSymbolName = nil
            faceTone = .calm
            faceCaption = nil
            cornerLines = [PressureReport.placeholder]
            line = PressureReport.placeholder
            accessibilityLabel = "No pressure from your iPhone yet"
            return
        }
        let age = entry.isStale ? Self.age(of: report, at: entry.date, locale: locale, calendar: calendar) : nil
        trendSymbolName = report.trend.symbolName
        tone = report.trend.tone
        trend = report.trend.phrase
        change = report.threeHourChange.map { change in
            let written = PressureChangeFormatStyle(unit: report.unit, locale: locale).format(change)
            return "\(written.digits) \(written.symbol) in 3 h"
        }
        let risk = report.risk.map { "\($0.word) risk" }
        self.risk = risk
        riskLevel = report.risk
        self.age = age?.full
        // One thing only on the circular and corner faces, as an arrow over the risk's words reads as the
        // risk going up or down: the risk when there is one, which is what the person looks for first.
        faceSymbolName = age == nil ? report.risk?.symbolName ?? report.trend.symbolName : PressureReport.staleSymbolName
        faceTone = report.risk?.tone ?? report.trend.tone
        faceCaption = age?.short ?? report.risk?.circularPhrase ?? report.trend.cornerPhrases.last
        cornerLines = (age?.full ?? risk).map { [$0] } ?? report.trend.cornerPhrases
        line = Self.line(trend: report.trend, risk: risk, age: age?.full)
        let spokenAge = age.map { ", from \($0.full)" } ?? ""
        // Names the main kind, which the risk is for, as the watch app's screen does; the faces have no room.
        let spokenRisk = report.risk.map { "\($0.word) \(report.mainKind.name) risk for the next 24 hours" }
        accessibilityLabel = ["\(report.trend.phrase)\(spokenAge)", spokenRisk].compactMap { $0 }.joined(separator: ". ")
    }

    // The watch cuts the line off at about 27 characters where it curves it along the dial (the Utility
    // face, on a 46 mm watch), which "Pressure falling · Moderate risk" is past, so beside the risk or
    // the age the trend is its arrow after the word it is about; alone, it is in words.
    /// The inline face's line for `trend`, with `age` once the report is old, else with `risk`.
    private static func line(trend: PressureTendency.Trend, risk: String?, age: String?) -> String {
        if let second = age ?? risk, let arrow = trend.arrow {
            "Pressure \(arrow) · \(second)"
        } else if let age {
            "Pressure from \(age)"
        } else {
            risk ?? trend.phrase
        }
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

extension PressureTendency.Trend {
    // The corner's curve, measured in all four of Infograph's corners, where the watch writes it in
    // capitals: a 49 mm watch holds "Pressure falling", a 40 mm one cuts it, "Pressure rising" and
    // "Pressure steady" off and holds nothing wider than "Pressure down", which Bold Text cuts off too. So
    // each trend has a shorter wording, and last the pressure's name alone, whose arrow tells the trend, as
    // on the circular face. The arrow's slope alone tells a fast fall. Rejected: the shorter words on every
    // watch, as the larger ones hold the words the other faces use; and smaller, condensed or tightened
    // type, which the watch ignores there.
    /// The trend in the wordings the corner face picks from, the longest first. The last is the circular
    /// face's too.
    fileprivate var cornerPhrases: [String] {
        switch self {
        case .rising: ["Pressure rising", "Pressure up", "Pressure"]
        case .steady: ["Pressure steady", "Pressure flat", "Pressure"]
        case .falling, .fallingFast: ["Pressure falling", "Pressure down", "Pressure"]
        case .unknown: ["No trend yet"]
        }
    }

    /// How much the trend asks of the person's attention, as the iPhone's home screen colors it.
    fileprivate var tone: PressureWidgetLabel.Tone {
        switch self {
        case .rising, .steady, .unknown: .calm
        case .falling: .notable
        case .fallingFast: .strong
        }
    }
}

extension RiskLevel {
    // One line under the symbol holds about nine characters: "Moderate risk" broke within its first word,
    // or was cut off at the larger text sizes, and "Mod." is harder to read than a whole word. The level's
    // symbol, the same on every face and in the watch's legend, still says it is the risk.
    /// The level in the few words the circular face has room for.
    fileprivate var circularPhrase: String {
        switch self {
        case .low, .high: "\(word) risk"
        case .moderate: word
        }
    }

    /// How much the level asks of the person's attention, as the iPhone's home screen colors it.
    var tone: PressureWidgetLabel.Tone {
        switch self {
        case .low: .calm
        case .moderate: .notable
        case .high: .strong
        }
    }
}
