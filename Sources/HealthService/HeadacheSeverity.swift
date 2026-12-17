/// How bad a headache in Health was, in the steps of HealthKit's `HKCategoryValueSeverity`.
package enum HeadacheSeverity: Sendable, Hashable, CaseIterable {
    /// Recorded without a severity.
    case unspecified
    /// Recorded as not present: a record that the person had no headache.
    case notPresent
    case mild
    case moderate
    case severe
}
