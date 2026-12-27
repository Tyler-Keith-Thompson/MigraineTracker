// Named for scikit-learn's StandardScaler, which does the same; the missing values and their
// indicator columns follow its MissingIndicator, and the columns that didn't vary its
// VarianceThreshold.
/// Puts each feature on one scale, so the regression's learning rate and penalty treat them alike,
/// and marks the missing ones rather than guess them.
///
/// Each of a ``FeatureVector``'s numbers becomes its distance from the mean of that number over the
/// training examples that have it, in standard deviations, and 0, the mean, when it is missing.
/// After the scaled numbers come as many indicators, 1 where a number is missing and 0 where
/// it isn't, so the regression learns what a missing number means instead of taking it for the mean.
///
/// A scaled number is held to ``limit`` standard deviations either side of the mean. A number of the
/// row that didn't vary over the training examples is 0 in every row, whatever the vector holds: a
/// feature no example had, or that all had alike (one whose deviation is below
/// ``smallestDeviation(around:)``), and the indicator of a feature every example had, or none did.
/// Its weight learns nothing, so a value the training never saw can't move a prediction.
///
/// What the person logged (``FeatureGroup/isLogged``) is left on its own scale, a mean of 0 and a
/// deviation of 1, and its indicators are never fitted.
struct StandardScaler: Hashable, Sendable {
    // Five: a pressure or a change past five deviations from the person's own is rare enough that
    // its exact distance tells the model nothing more, and a number the training barely saw (the
    // barometer at altitude, against a few readings at sea level) would otherwise swamp every other
    // weight. The hours fitted are held the same way, so the model learns on the scale it predicts
    // on.
    /// How many standard deviations from the mean a scaled number may be, either side.
    static let limit = 5.0

    /// Each feature's mean over the examples that have it, or 0 when none has it.
    let means: [Double]
    /// Each feature's standard deviation over the examples that have it, or 1 when it doesn't vary.
    let deviations: [Double]
    /// Whether each of a row's numbers varied over the training examples: each feature's scaled
    /// value, then each one's indicator.
    let varies: [Bool]

    /// How many numbers a scaled row holds: each feature's scaled value, then each one's indicator.
    var width: Int {
        varies.count
    }

    // Around the mean, a kind logged once a month would sit a little below 0 on every other day and
    // far above it on the one after, and its uncertainty would widen every risk; at its own 0 it says
    // nothing until something is logged.
    // The log's numbers are missing only at the hours before the person began logging, and of those a
    // model learns only from the ones an attack followed. An indicator would mark exactly the first
    // attack's hours, and take the credit for whatever the weather did then.
    /// The scaler of `vectors`, the training examples' features.
    ///
    /// - Complexity: O(*n*) for *n* vectors.
    init(fitting vectors: [FeatureVector]) {
        let columns = (0 ..< FeatureVector.count).map { column in vectors.compactMap { $0.values[column] } }
        let averages = columns.map(\.mean)
        let spreads = zip(columns, averages).map { column, mean in column.spread(around: mean) }
        let isLogged = FeatureGroup.columns.map(\.isLogged)
        means = zip(averages, isLogged).map { $1 ? 0 : $0 }
        deviations = zip(spreads, isLogged).map { $1 ? 1 : $0 ?? 1 }
        // An indicator varies when some examples have the feature and some don't.
        varies = spreads.map { $0 != nil } + zip(columns, isLogged).map { !$1 && !$0.isEmpty && $0.count < vectors.count }
    }

    /// A scaler with the means, deviations and varying numbers given, as a stored model holds them.
    init(means: [Double], deviations: [Double], varies: [Bool]) {
        self.means = means
        self.deviations = deviations
        self.varies = varies
    }

    /// The row the regression reads for `vector`: its scaled numbers, each held to ``limit``, then
    /// its indicators, each 0 where it didn't vary over the training examples.
    ///
    /// - Complexity: O(1).
    func row(_ vector: FeatureVector) -> [Double] {
        let scaled = vector.values.indices.map { column in
            vector.values[column].map { (($0 - means[column]) / deviations[column]).clamped(to: Self.limit) } ?? 0
        }
        let indicators: [Double] = vector.values.map { $0 == nil ? 1 : 0 }
        return zip(scaled + indicators, varies).map { number, varies in varies ? number : 0 }
    }

    // Relative to the mean: seven readings of 980.1 hPa have a deviation of about 1e-13 rather than 0,
    // the rounding of their sum, and that rounding grows with the numbers' size. A billionth of the
    // mean is far above any rounding and far below any spread a barometer can measure.
    /// The least standard deviation a feature of `mean` varies by; one below it is taken as no
    /// spread.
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
    /// The standard deviation around `mean`, or `nil` when there are no numbers or it is below the
    /// smallest the scaler counts as a spread.
    fileprivate func spread(around mean: Double) -> Double? {
        guard !isEmpty else { return nil }
        let deviation = (map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(count)).squareRoot()
        return deviation >= StandardScaler.smallestDeviation(around: mean) ? deviation : nil
    }
}
