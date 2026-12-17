import TrainingSetModule

/// The general rule that stands in for the model until the person has logged enough migraines
/// (charter D4): a drop of 6 hPa or more in the weather's sea-level pressure within the last
/// 24 hours means a high risk, and anything else a low one.
///
/// A drop within 24 hours is the weather series' change over the last 1, 3, 6, 12 or 24 hours,
/// whichever it has. A change it doesn't have counts for nothing, and the barometer's never counts:
/// it moves with the person's altitude.
public enum PressureDropRule {
    /// The drop that means a high risk, in hectopascals.
    public static let drop = 6.0

    /// The risk the rule gives for `features`.
    ///
    /// - Parameter features: The pressure features of the hour the risk is for.
    /// - Returns: ``RiskLevel/high`` when the weather series fell by ``drop`` or more over any of
    ///   the spans it has a change for, and ``RiskLevel/low`` otherwise.
    public static func level(for features: TrainingExample.Features) -> RiskLevel {
        features.weather.changes.contains { $0 <= -drop } ? .high : .low
    }
}

extension TrainingExample.SeriesFeatures {
    /// The changes the series has, over 1, 3, 6, 12 and 24 hours.
    fileprivate var changes: [Double] {
        [rateOfChange, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange].compactMap(\.self)
    }
}
