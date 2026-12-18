// Codable so the service can keep the fitted model, sealed. Decoding checks what the model's math
// relies on, so a stored model from another version, with another number of features, fails to
// decode rather than weigh features against the wrong weights; with an error of its own, so the
// service can fit the model again and keep the rest of what it stored.
extension LogisticRegression: Codable {
    private enum CodingKeys: String, CodingKey {
        case means
        case deviations
        case weights
        case bias
    }

    /// The model `decoder` holds.
    ///
    /// - Throws: ``FeatureCountMismatch`` when it doesn't hold a mean and a deviation for each feature
    ///   and a weight for each scaled number, as a model fitted to another version's features
    ///   doesn't; `DecodingError.dataCorrupted` when one of them isn't finite, a deviation isn't
    ///   above 0, or the intercept isn't finite; and what `decoder` throws.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let means = try container.decode([Double].self, forKey: .means)
        let deviations = try container.decode([Double].self, forKey: .deviations)
        let weights = try container.decode([Double].self, forKey: .weights)
        let bias = try container.decode(Double.self, forKey: .bias)
        guard means.count == FeatureVector.count, deviations.count == FeatureVector.count, weights.count == StandardScaler.width else {
            throw FeatureCountMismatch()
        }
        guard (means + weights + [bias]).allSatisfy(\.isFinite), deviations.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            let context = DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Not a model the features can be weighed by")
            throw DecodingError.dataCorrupted(context)
        }
        self.init(scaler: StandardScaler(means: means, deviations: deviations), weights: weights, bias: bias)
    }

    /// Writes the model's means, deviations, weights and intercept to `encoder`.
    ///
    /// - Throws: What `encoder` throws.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(scaler.means, forKey: .means)
        try container.encode(scaler.deviations, forKey: .deviations)
        try container.encode(weights, forKey: .weights)
        try container.encode(bias, forKey: .bias)
    }
}

extension LogisticRegression {
    /// A stored model held another number of features or weights than this version's, so it was
    /// fitted to other features.
    public struct FeatureCountMismatch: Error, Hashable, Sendable {
        /// The error.
        public init() {}
    }
}
