/// The Health data read for the prediction: each kind's samples, a kind with none (refused, never
/// recorded, or not read) empty, the kinds HealthKit couldn't read, and the doses taken of the
/// medications the person shares, when they were read, and whether HealthKit couldn't read them.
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
    // Kept apart from the samples so a reader can tell a kind HealthKit failed to read, which may
    // read the next time, from one with nothing in it, as a refused kind reads.
    /// The kinds HealthKit couldn't read, each left out of the samples; empty when every kind it
    /// was asked for was read.
    public let unreadKinds: Set<HealthDataType>
    // Apart from medicationDoses' nil, which a person who shares no medication reads as too: only a
    // failed read may give the doses the next time.
    /// Whether HealthKit couldn't read the doses, which are then `nil`; `false` when they were read
    /// or the person shares no medication.
    public let medicationDosesUnread: Bool

    /// The samples and doses given; no samples for any kind, every kind read and the doses not read
    /// unless given.
    ///
    /// - Parameters:
    ///   - samples: Each kind's samples, in any order.
    ///   - medicationDoses: The doses taken, in any order, or `nil` when they weren't read.
    ///   - unreadKinds: The kinds HealthKit couldn't read.
    ///   - medicationDosesUnread: Whether HealthKit couldn't read the doses.
    public init(
        _ samples: [HealthDataType: [HealthSample]] = [:],
        medicationDoses: [MedicationDose]? = nil,
        unreadKinds: Set<HealthDataType> = [],
        medicationDosesUnread: Bool = false
    ) {
        self.samples = samples.filter { !$0.value.isEmpty }
        self.medicationDoses = medicationDoses
        self.unreadKinds = unreadKinds
        self.medicationDosesUnread = medicationDosesUnread
    }

    /// The samples of `type`, in the order given; empty when there are none.
    public subscript(type: HealthDataType) -> [HealthSample] {
        samples[type] ?? []
    }

    /// These samples with `medicationDoses` as the doses taken.
    func with(medicationDoses: [MedicationDose]?) -> HealthSamples {
        HealthSamples(samples, medicationDoses: medicationDoses, unreadKinds: unreadKinds)
    }

    /// These samples with the doses named unread, and none taken.
    func withMedicationDosesUnread() -> HealthSamples {
        HealthSamples(samples, unreadKinds: unreadKinds, medicationDosesUnread: true)
    }

    /// Whether no kind has a sample and no dose was taken, whether or not the doses were read.
    public var isEmpty: Bool {
        samples.isEmpty && (medicationDoses ?? []).isEmpty
    }
}
