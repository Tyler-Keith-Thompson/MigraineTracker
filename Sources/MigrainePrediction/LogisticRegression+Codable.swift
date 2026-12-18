// Codable so the service can keep the fitted model, sealed. Decoding checks what the model's math
// relies on, so a stored model from another version, of other features, fails to decode rather than
// weigh features against the wrong weights; with an error of its own, so the service can fit the
// model again and keep the rest of what it stored.
extension LogisticRegression: Codable {
    private enum CodingKeys: String, CodingKey {
        case featureSet
        case means
        case deviations
        case varies
        case weights
        case bias
    }

    /// The model `decoder` holds.
    ///
    /// - Throws: ``FeatureCountMismatch`` when it names no feature set this version knows, or doesn't
    ///   hold a mean and a deviation for each of the set's features and, for each scaled number,
    ///   whether it varied and a weight, as a model fitted to another version's features doesn't;
    ///   `DecodingError.dataCorrupted` when a mean, a weight or the intercept isn't finite or a
    ///   deviation isn't above 0; and what `decoder` throws.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Optional, so a model kept before the feature sets, or by a version with a set this one
        // doesn't know, reads as one of other features rather than as damaged.
        guard let featureSet = try container.decodeIfPresent(String.self, forKey: .featureSet).flatMap(FeatureSet.init(rawValue:)),
              let varies = try container.decodeIfPresent([Bool].self, forKey: .varies)
        else {
            throw FeatureCountMismatch()
        }
        let means = try container.decode([Double].self, forKey: .means)
        let deviations = try container.decode([Double].self, forKey: .deviations)
        let weights = try container.decode([Double].self, forKey: .weights)
        let bias = try container.decode(Double.self, forKey: .bias)
        let count = featureSet.count
        guard means.count == count, deviations.count == count, varies.count == 2 * count, weights.count == 2 * count else {
            throw FeatureCountMismatch()
        }
        guard (means + weights + [bias]).allSatisfy(\.isFinite), deviations.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            let context = DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Not a model the features can be weighed by")
            throw DecodingError.dataCorrupted(context)
        }
        self.init(
            featureSet: featureSet,
            scaler: StandardScaler(means: means, deviations: deviations, varies: varies),
            weights: weights,
            bias: bias
        )
    }

    /// Writes the model's feature set, means, deviations, the numbers that varied, weights and
    /// intercept to `encoder`.
    ///
    /// - Throws: What `encoder` throws.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(featureSet.rawValue, forKey: .featureSet)
        try container.encode(scaler.means, forKey: .means)
        try container.encode(scaler.deviations, forKey: .deviations)
        try container.encode(scaler.varies, forKey: .varies)
        try container.encode(weights, forKey: .weights)
        try container.encode(bias, forKey: .bias)
    }
}

extension LogisticRegression {
    /// A stored model was fitted to other features than this version's: another feature set, or
    /// another number of features or weights.
    public struct FeatureCountMismatch: Error, Hashable, Sendable {
        /// The error.
        public init() {}
    }
}
