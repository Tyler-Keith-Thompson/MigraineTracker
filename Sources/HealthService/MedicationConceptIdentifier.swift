// HealthKit's identifier of a medication (HKHealthConceptIdentifier) has no value of its own to
// copy, only equality, and the tests on the Mac have no HealthKit to make one. So the store wraps
// HealthKit's object, and a test wraps any value of its own, such as a string; two identifiers are
// equal only when they wrap equal values of the same type. Rejected: archiving HealthKit's object
// to bytes, which equal objects needn't archive to alike.
/// Which medication a dose was logged for, as the Health store names it.
package struct MedicationConceptIdentifier: Hashable, Sendable {
    /// The store's own identifier.
    private let value: any Hashable & Sendable

    /// The identifier wrapping `value`.
    ///
    /// - Parameter value: The store's identifier of the medication.
    package init(_ value: some Hashable & Sendable) {
        self.value = value
    }

    package static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.value.isEqual(to: rhs.value)
    }

    package func hash(into hasher: inout Hasher) {
        value.hash(into: &hasher)
    }
}

extension Hashable {
    /// Whether `other` is a value of this type equal to this one.
    fileprivate func isEqual(to other: any Hashable) -> Bool {
        (other as? Self) == self
    }
}
