import TrainingSetModule

/// One hour's features as the regression reads them: fifty-two numbers in a fixed order, each `nil`
/// when the history doesn't have it.
///
/// The order is the weather series' pressure level and its changes over 1, 3, 6, 12 and 24 hours,
/// then the barometer's, the same six, all in hectopascals; the barometer's are all `nil` for an
/// hour it has no pressure at. Then the weather source's conditions, five numbers each: the
/// temperature, the dew point, the apparent temperature (degrees Celsius), the relative humidity,
/// the cloud cover (percent), the wind speed and the gusts (kilometers an hour), each its level and
/// its changes over 3, 6, 12 and 24 hours; and last the precipitation (millimeters), the hour's and
/// its totals over 3, 6, 12 and 24 hours. A condition's five are all `nil` for an hour it has no
/// value at.
struct FeatureVector: Hashable, Sendable {
    /// How many numbers a vector holds.
    static let count = 2 * pressureCount + 8 * conditionCount

    /// How many numbers a pressure series gives: its level and five changes.
    private static let pressureCount = 6
    /// How many numbers a condition gives: its level and four changes, or the precipitation's hour and
    /// four totals.
    private static let conditionCount = 5

    /// The numbers, each `nil` when it is missing.
    let values: [Double?]

    /// The vector of `features`.
    init(_ features: TrainingExample.Features) {
        let conditions = features.conditions
        values = features.weather.values
            + (features.barometer?.values ?? Self.missing(Self.pressureCount))
            + [
                conditions.temperature, conditions.dewPoint, conditions.apparentTemperature, conditions.relativeHumidity,
                conditions.cloudCover, conditions.windSpeed, conditions.windGusts
            ].flatMap { $0?.values ?? Self.missing(Self.conditionCount) }
            + (conditions.precipitation?.values ?? Self.missing(Self.conditionCount))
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
    /// The condition's level and changes, in the vector's order.
    fileprivate var values: [Double?] {
        [level, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]
    }
}

extension TrainingExample.PrecipitationFeatures {
    /// The precipitation's hour and totals, in the vector's order.
    fileprivate var values: [Double?] {
        [lastHour, threeHourTotal, sixHourTotal, twelveHourTotal, twentyFourHourTotal]
    }
}
