/// The Health data read for the prediction: each kind's samples, a kind with none (refused, or
/// never recorded) empty.
public struct HealthSamples: Hashable, Sendable {
    // Kinds with no samples aren't kept, so samples read as empty for every kind equal none at all.
    private let samples: [HealthDataType: [HealthSample]]

    /// The samples given, by kind; no samples for any kind unless given.
    ///
    /// - Parameter samples: Each kind's samples, in any order.
    public init(_ samples: [HealthDataType: [HealthSample]] = [:]) {
        self.samples = samples.filter { !$0.value.isEmpty }
    }

    /// The samples of `type`, in the order given; empty when there are none.
    public subscript(type: HealthDataType) -> [HealthSample] {
        samples[type] ?? []
    }

    /// Whether no kind has a sample.
    public var isEmpty: Bool {
        samples.isEmpty
    }
}
