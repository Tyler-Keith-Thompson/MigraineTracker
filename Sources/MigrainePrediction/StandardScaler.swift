// Named for scikit-learn's StandardScaler, which does the same; the missing values and their
// indicator columns follow its MissingIndicator.
/// Puts each feature on one scale, so the regression's learning rate and penalty treat them alike,
/// and marks the missing ones rather than guess them.
///
/// Each of a ``FeatureVector``'s numbers becomes its distance from the mean of that number over the
/// training examples that have it, in standard deviations, and 0, the mean, when it is missing.
/// After the twelve scaled numbers come twelve indicators, 1 where a number is missing and 0 where
/// it isn't, so the regression learns what a missing number means instead of taking it for the mean.
///
/// A scaled number is held to ``limit`` standard deviations either side of the mean, and a feature
/// whose deviation is too small to divide by (``smallestDeviation(around:)``) is divided by 1.
struct StandardScaler: Hashable, Sendable, Codable {
    /// How many numbers a scaled row holds: each feature's scaled value, then each one's indicator.
    static let width = 2 * FeatureVector.count

    // Five: a pressure or a change past five deviations from the person's own is rare enough that
    // its exact distance tells the model nothing more, and a number the training barely saw (the
    // barometer at altitude, against a few readings at sea level) would otherwise swamp every other
    // weight. The hours fitted are held the same way, so the model learns on the scale it predicts
    // on.
    /// How many standard deviations from the mean a scaled number may be, either side.
    static let limit = 5.0

    /// Each feature's mean over the examples that have it, or 0 when none has it.
    let means: [Double]
    /// Each feature's standard deviation over the examples that have it, or 1 when none has it or
    /// it varies by less than ``smallestDeviation(around:)``.
    let deviations: [Double]

    /// The scaler of `vectors`, the training examples' features.
    ///
    /// - Complexity: O(*n*) for *n* vectors.
    init(fitting vectors: [FeatureVector]) {
        let columns = (0 ..< FeatureVector.count).map { column in vectors.compactMap { $0.values[column] } }
        means = columns.map(\.mean)
        deviations = zip(columns, means).map { column, mean in column.deviation(around: mean) }
    }

    /// A scaler with the means and deviations given, as a stored model holds them.
    init(means: [Double], deviations: [Double]) {
        self.means = means
        self.deviations = deviations
    }

    /// The row the regression reads for `vector`: its scaled numbers, each held to ``limit``, then
    /// its indicators.
    ///
    /// - Complexity: O(1).
    func row(_ vector: FeatureVector) -> [Double] {
        let scaled = vector.values.indices.map { column in
            vector.values[column].map { (($0 - means[column]) / deviations[column]).clamped(to: Self.limit) } ?? 0
        }
        return scaled + vector.values.map { $0 == nil ? 1 : 0 }
    }

    // Relative to the mean: seven readings of 980.1 hPa have a deviation of about 1e-13 rather than 0,
    // the rounding of their sum, and that rounding grows with the numbers' size. A billionth of the
    // mean is far above any rounding and far below any spread a barometer can measure.
    /// The least standard deviation a feature of `mean` is divided by; one below it is taken as no
    /// spread, and the feature is divided by 1.
    static func smallestDeviation(around mean: Double) -> Double {
        1e-9 * Swift.max(1, abs(mean))
    }
}

extension Double {
    /// The number, held to `limit` either side of 0.
    fileprivate func clamped(to limit: Double) -> Double {
        Swift.min(Swift.max(self, -limit), limit)
    }
}

extension [Double] {
    /// The mean, or 0 when there are no numbers.
    fileprivate var mean: Double {
        isEmpty ? 0 : reduce(0, +) / Double(count)
    }

    // The population's deviation rather than the sample's: the examples are all the scaler sees.
    /// The standard deviation around `mean`, or 1 when it is below the smallest the scaler divides by
    /// or there are no numbers, so dividing by it leaves a feature that doesn't vary at 0.
    fileprivate func deviation(around mean: Double) -> Double {
        guard !isEmpty else { return 1 }
        let deviation = (map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(count)).squareRoot()
        return deviation >= StandardScaler.smallestDeviation(around: mean) ? deviation : 1
    }
}
