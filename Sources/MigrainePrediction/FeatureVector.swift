import TrainingSetModule

/// One hour's features as the regression reads them: the numbers of a ``FeatureSet`` in a fixed
/// order, each `nil` when the history doesn't have it.
///
/// The order is the weather series' pressure level and its changes over 1, 3, 6, 12 and 24 hours,
/// then the barometer's, the same six, all in hectopascals; the barometer's are all `nil` for an
/// hour it has no pressure at. With the conditions, the weather source's come next, four numbers
/// each: the temperature, the dew point, the apparent temperature (degrees Celsius), the relative
/// humidity, the cloud cover (percent), the wind speed and the gusts (kilometers an hour), each its
/// changes over 3, 6, 12 and 24 hours; and last the precipitation (millimeters), five numbers, the
/// hour's and its totals over 3, 6, 12 and 24 hours. A condition's numbers are all `nil` for an
/// hour it has no value at.
struct FeatureVector: Hashable, Sendable {
    /// How many numbers the pressure gives: each series' level and five changes.
    static let pressureCount = 2 * seriesCount
    /// How many numbers the weather's other conditions give: four changes each, and the
    /// precipitation's hour and four totals.
    static let conditionsCount = 7 * changeCount + precipitationCount

    /// How many numbers a pressure series gives: its level and five changes.
    private static let seriesCount = 6
    /// How many numbers a condition gives: its four changes.
    private static let changeCount = 4
    /// How many numbers the precipitation gives: its hour and four totals.
    private static let precipitationCount = 5

    /// The numbers, each `nil` when it is missing.
    let values: [Double?]

    /// The vector of `features`' numbers in `set`.
    init(_ features: TrainingExample.Features, set: FeatureSet) {
        let pressure = features.weather.values + (features.barometer?.values ?? Self.missing(Self.seriesCount))
        switch set {
        case .pressure:
            values = pressure
        case .pressureAndConditions:
            let conditions = features.conditions
            values = pressure
                + [
                    conditions.temperature, conditions.dewPoint, conditions.apparentTemperature, conditions.relativeHumidity,
                    conditions.cloudCover, conditions.windSpeed, conditions.windGusts
                ].flatMap { $0?.values ?? Self.missing(Self.changeCount) }
                + (conditions.precipitation?.values ?? Self.missing(Self.precipitationCount))
        }
    }

    /// Whether every number it has is finite.
    var isFinite: Bool {
        values.allSatisfy { $0?.isFinite ?? true }
    }

    /// `count` missing numbers.
    private static func missing(_ count: Int) -> [Double?] {
        Array(repeating: nil, count: count)
    }
}

extension TrainingExample.SeriesFeatures {
    /// The series' level and changes, in the vector's order.
    fileprivate var values: [Double?] {
        [level, rateOfChange, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]
    }
}

extension TrainingExample.ConditionFeatures {
    /// The condition's changes, in the vector's order.
    fileprivate var values: [Double?] {
        [threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]
    }
}

extension TrainingExample.PrecipitationFeatures {
    /// The precipitation's hour and totals, in the vector's order.
    fileprivate var values: [Double?] {
        [lastHour, threeHourTotal, sixHourTotal, twelveHourTotal, twentyFourHourTotal]
    }
}
