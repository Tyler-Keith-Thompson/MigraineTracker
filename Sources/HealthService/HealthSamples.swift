/// The Health data read for the prediction: each kind's samples, a kind with none (refused, or
/// never recorded) empty, and the doses taken of the medications the person shares, when they were
/// read.
public struct HealthSamples: Hashable, Sendable {
    // Kinds with no samples aren't kept, so samples read as empty for every kind equal none at all.
    private let samples: [HealthDataType: [HealthSample]]
    // Optional so a person who shares medications and took none in the span (an empty list) is
    // told apart from one whose doses weren't read; the features count the first as no doses and
    // leave the second missing.
    /// The doses taken of the medications the person shares, in the order given; empty when they
    /// took none in the span read, and `nil` when the doses weren't read: the person shares no
    /// medication, the device keeps no Health data, or the read failed.
    public let medicationDoses: [MedicationDose]?

    /// The samples and doses given; no samples for any kind and doses not read unless given.
    ///
    /// - Parameters:
    ///   - samples: Each kind's samples, in any order.
    ///   - medicationDoses: The doses taken, in any order, or `nil` when they weren't read.
    public init(_ samples: [HealthDataType: [HealthSample]] = [:], medicationDoses: [MedicationDose]? = nil) {
        self.samples = samples.filter { !$0.value.isEmpty }
        self.medicationDoses = medicationDoses
    }

    /// The samples of `type`, in the order given; empty when there are none.
    public subscript(type: HealthDataType) -> [HealthSample] {
        samples[type] ?? []
    }

    /// Whether no kind has a sample and no dose was taken, whether or not the doses were read.
    public var isEmpty: Bool {
        samples.isEmpty && (medicationDoses ?? []).isEmpty
    }
}
