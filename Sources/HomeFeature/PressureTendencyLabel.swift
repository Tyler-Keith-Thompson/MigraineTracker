import Foundation
import PressureTrend
import PressureUnits

/// What the home screen shows and speaks for the pressure's trend: an arrow, the trend in words, and
/// the changes over three and twenty-four hours in the person's unit.
struct PressureTendencyLabel: Equatable {
    /// The SF Symbol drawn beside the words, or `nil` when the trend is unknown. It only decorates:
    /// the words say the same.
    let symbolName: String?
    /// The trend in words: "Falling fast", "No trend yet".
    let title: String
    /// One line per change the readings tell, "-2.4 hPa in 3 hours", or what it takes to tell the
    /// trend when they can't.
    let details: [String]
    /// The trend and the changes as one sentence for VoiceOver:
    /// "Pressure falling fast, -2.4 hectopascals in 3 hours".
    let accessibilityLabel: String

    /// The label for `tendency` with its changes in `unit`, written for `locale`.
    ///
    /// - Parameters:
    ///   - tendency: The trend and changes to describe.
    ///   - unit: The unit the changes are shown in.
    ///   - locale: The language and region the numbers are written for.
    init(_ tendency: PressureTendency, in unit: PressureUnit, locale: Locale) {
        let style = PressureChangeFormatStyle(unit: unit, locale: locale)
        let changes = [(tendency.threeHourChange, 3), (tendency.twentyFourHourChange, 24)].compactMap { change, hours in
            change.map { (style.format($0), hours) }
        }
        let written = changes.map { change, hours in "\(change.digits) \(change.symbol) in \(hours) hours" }
        let spoken = changes.map { change, hours in "\(change.spoken) in \(hours) hours" }
        symbolName = tendency.trend.symbolName
        title = tendency.trend.title
        switch tendency.trend {
        case .unknown:
            details = [Self.unknownDetail] + written
            accessibilityLabel = (["No pressure trend yet. \(Self.unknownDetail)"] + spoken).joined(separator: " ")
        case .rising, .steady, .falling, .fallingFast:
            details = written
            accessibilityLabel = (["Pressure \(tendency.trend.title.lowercased())"] + spoken).joined(separator: ", ")
        }
    }

    // The trend comes from the weather source alone, so it waits for that source's readings of the
    // last three hours; the words say what it waits for rather than that something is wrong.
    /// What the screen says it needs before it can tell the trend.
    private static let unknownDetail = "It shows once weather data for the last 3 hours is in."
}

extension PressureTendency.Trend {
    // Arrows in the direction the pressure goes, and for a fast fall a filled circle around the
    // arrow, so that it differs from a plain fall by its shape as well as its words. Rejected:
    // `arrow.down.to.line`, which reads as the pressure bottoming out.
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
