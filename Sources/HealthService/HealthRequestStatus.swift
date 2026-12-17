/// Whether asking for Health access would show the person anything, as HealthKit's
/// `HKAuthorizationRequestStatus` reports it.
package enum HealthRequestStatus: Sendable, Hashable {
    /// HealthKit can't say.
    case unknown
    /// The person hasn't been asked about every type yet; asking shows HealthKit's sheet.
    case shouldRequest
    /// The person has been asked about every type; asking again shows nothing.
    case unnecessary
}
