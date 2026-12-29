import Foundation

// The barometer's too, by the same rule, though it is read by the minute: its points of 5 or 30 minutes are
// finer than the weather's hour, which reads as the pressure then, and "30-minute averages" would only add words.
/// What each point of a single chart's line averages, once that is more than an hour.
struct PointAverage: Equatable {
    /// How many hours a point stands for, 2 or more.
    private let hours: Int

    /// The average a point `width` seconds wide is, or nil for one of an hour or less.
    init?(over width: TimeInterval) {
        guard width > 3_600 else { return nil }
        hours = Int(width / 3_600)
    }

    /// "2-hour averages", "Daily averages" or "2-day averages".
    var words: String {
        switch hours {
        case 24: "Daily averages"
        case let hours where hours.isMultiple(of: 24): "\(hours / 24)-day averages"
        default: "\(hours)-hour averages"
        }
    }
}
