import TrainingSetModule

/// One hour's features as the regression reads them: twelve numbers in a fixed order, each `nil`
/// when the history doesn't have it.
///
/// The order is the weather series' level and its changes over 1, 3, 6, 12 and 24 hours, then the
/// barometer's, the same six. The barometer's are all `nil` for an hour it has no pressure at.
struct FeatureVector: Hashable, Sendable {
    /// How many numbers a vector holds.
    static let count = 12

    /// The numbers, in hectopascals, each `nil` when it is missing.
    let values: [Double?]

    /// The vector of `features`.
    init(_ features: TrainingExample.Features) {
        values = features.weather.values + (features.barometer?.values ?? Array(repeating: nil, count: Self.count / 2))
    }

    /// Whether every number it has is finite.
    var isFinite: Bool {
        values.allSatisfy { $0?.isFinite ?? true }
    }
}

extension TrainingExample.SeriesFeatures {
    /// The series' level and changes, in the vector's order.
    fileprivate var values: [Double?] {
        [level, rateOfChange, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]
    }
}
