import Foundation
import PressureTrend
import PressureUnits

/// What the home screen shows and speaks for the pressure's trend: an arrow, the change over three
/// hours on the trend's line and over twenty-four in its details, in the person's unit.
struct PressureTendencyLabel: Equatable {
    /// How much the trend asks of the person's attention, which colors its arrow.
    enum Tone: Equatable {
        /// Rising or steady, in `Color.front`.
        case calm
        /// Falling, in `Color.amber`.
        case notable
        /// Falling fast, in `Color.signal`.
        case strong
    }

    /// The SF Symbol drawn beside the change, or `nil` when the trend is unknown. Its shape says the
    /// direction, so the color isn't alone in saying it, and the words say the same to VoiceOver.
    let symbolName: String?
    /// How the arrow is colored.
    let tone: Tone
    /// The trend in words: "Falling fast", "No trend yet".
    let title: String
    /// The change over three hours, as the trend's line writes it: "-1.5 hPa in 3 h"; `nil` when
    /// the readings can't tell it.
    let threeHours: String?
    /// The change over twenty-four hours, as the details write it: "-6.5 hPa in 24 hours"; `nil`
    /// when the readings can't tell it.
    let twentyFourHours: String?
    /// What it takes to tell the trend, while the readings can't: "It shows once weather data for
    /// the last 3 hours is in."
    let waiting: String?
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
        let three = tendency.threeHourChange.map(style.format)
        let day = tendency.twentyFourHourChange.map(style.format)
        let spoken = [three.map { "\($0.spoken) in 3 hours" }, day.map { "\($0.spoken) in 24 hours" }].compactMap(\.self)
        symbolName = tendency.trend.symbolName
        tone = tendency.trend.tone
        title = tendency.trend.title
        threeHours = three.map { "\($0.digits) \($0.symbol) in 3 h" }
        twentyFourHours = day.map { "\($0.digits) \($0.symbol) in 24 hours" }
        switch tendency.trend {
        case .unknown:
            waiting = Self.unknownDetail
            accessibilityLabel = (["\(tendency.trend.phrase). \(Self.unknownDetail)"] + spoken).joined(separator: " ")
        case .rising, .steady, .falling, .fallingFast:
            waiting = nil
            accessibilityLabel = ([tendency.trend.phrase] + spoken).joined(separator: ", ")
        }
    }

    // The trend comes from the weather source alone, so it waits for that source's readings of the
    // last three hours; the words say what it waits for rather than that something is wrong.
    /// What the screen says it needs before it can tell the trend.
    private static let unknownDetail = "It shows once weather data for the last 3 hours is in."
}

extension PressureTendency.Trend {
    // A fall asks more of a person whose migraines follow one than a rise does, and a fast fall
    // more again.
    /// How much the trend asks of the person's attention.
    fileprivate var tone: PressureTendencyLabel.Tone {
        switch self {
        case .rising, .steady, .unknown: .calm
        case .falling: .notable
        case .fallingFast: .strong
        }
    }

    // Shorter than PressureTrend's `phrase`, which VoiceOver hears: on the screen the pressure's figure
    // stands over it.
    /// The trend in words, without naming the pressure.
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
