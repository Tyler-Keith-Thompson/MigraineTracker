/// Where a US Air Quality Index stands on the EPA's scale, in the words the EPA gives it.
///
/// An index is placed by its whole number, rounded half away from zero: 0 to 50 is good, 51 to 100
/// moderate, 101 to 150 unhealthy for sensitive groups, 151 to 200 unhealthy, 201 to 300 very
/// unhealthy, and 301 or more hazardous.
package enum AirQualityCategory: CaseIterable {
    case good
    case moderate
    case unhealthyForSensitiveGroups
    case unhealthy
    case veryUnhealthy
    case hazardous

    /// The category of `index`; one below 0 is good, and one past the scale hazardous.
    package init(index: Double) {
        self = switch index.rounded() {
        case ...50: .good
        case ...100: .moderate
        case ...150: .unhealthyForSensitiveGroups
        case ...200: .unhealthy
        case ...300: .veryUnhealthy
        default: .hazardous
        }
    }

    /// The category's name, as the EPA writes it: "Good", "Unhealthy for Sensitive Groups".
    package var name: String {
        switch self {
        case .good: "Good"
        case .moderate: "Moderate"
        case .unhealthyForSensitiveGroups: "Unhealthy for Sensitive Groups"
        case .unhealthy: "Unhealthy"
        case .veryUnhealthy: "Very Unhealthy"
        case .hazardous: "Hazardous"
        }
    }
}
