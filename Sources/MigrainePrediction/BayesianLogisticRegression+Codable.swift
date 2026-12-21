import Foundation

// Codable so the service can keep the fitted model, sealed. Decoding checks what the model's math
// relies on, so a stored model of other features fails to decode rather than weigh features against
// the wrong weights; with an error of its own, so the service can fit the model again and keep the
// rest of what it stored.
extension BayesianLogisticRegression: Codable {
    private enum CodingKeys: String, CodingKey {
        case featureSet
        case means
        case deviations
        case varies
        case weights
        case precision
        case usualProbability
    }

    /// The model `decoder` holds.
    ///
    /// - Throws: ``FeatureCountMismatch`` when it names no feature set this version knows, or doesn't
    ///   hold a mean and a deviation for each of the set's features, whether each scaled number
    ///   varied, a weight for each that did and the intercept, and the precision's factor of as many,
    ///   as a model fitted to another version's features doesn't; `DecodingError.dataCorrupted` when
    ///   a mean, a weight, the factor or the usual chance isn't finite, a deviation or one of the
    ///   factor's diagonal isn't above 0, or the usual chance isn't between 0 and 1; and what
    ///   `decoder` throws.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Optional, so a model kept by a version with a set this one doesn't know, or before the
        // posterior was kept, reads as one of other features rather than as damaged.
        guard let featureSet = try container.decodeIfPresent(String.self, forKey: .featureSet).flatMap(FeatureSet.init(rawValue:)),
              let varies = try container.decodeIfPresent([Bool].self, forKey: .varies),
              let packed = try container.decodeIfPresent([Double].self, forKey: .precision)
        else {
            throw FeatureCountMismatch()
        }
        let means = try container.decode([Double].self, forKey: .means)
        let deviations = try container.decode([Double].self, forKey: .deviations)
        let weights = try container.decode([Double].self, forKey: .weights)
        let usualProbability = try container.decode(Double.self, forKey: .usualProbability)
        let count = featureSet.count
        let width = varies.filter(\.self).count + 1
        guard means.count == count, deviations.count == count, varies.count == 2 * count, weights.count == width,
              packed.count == width * (width + 1) / 2
        else {
            throw FeatureCountMismatch()
        }
        let precision = CholeskyFactor(dimension: width, packed: packed)
        guard (means + weights).allSatisfy(\.isFinite), deviations.allSatisfy({ $0.isFinite && $0 > 0 }), precision.isValid,
              usualProbability > 0, usualProbability < 1
        else {
            let context = DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Not a model the features can be weighed by")
            throw DecodingError.dataCorrupted(context)
        }
        self.init(
            featureSet: featureSet,
            scaler: StandardScaler(means: means, deviations: deviations, varies: varies),
            weights: weights,
            precision: precision,
            usualProbability: usualProbability
        )
    }

    /// Writes the model's feature set, scaling, weights, precision and usual chance to `encoder`.
    ///
    /// - Throws: What `encoder` throws.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(featureSet.rawValue, forKey: .featureSet)
        try container.encode(scaler.means, forKey: .means)
        try container.encode(scaler.deviations, forKey: .deviations)
        try container.encode(scaler.varies, forKey: .varies)
        try container.encode(weights, forKey: .weights)
        try container.encode(precision.packed, forKey: .precision)
        try container.encode(usualProbability, forKey: .usualProbability)
    }
}

extension BayesianLogisticRegression {
    /// A stored model was fitted to other features than this version's: another feature set, or
    /// another number of features or weights.
    public struct FeatureCountMismatch: Error, Hashable, Sendable {
        /// The error.
        public init() {}
    }
}
