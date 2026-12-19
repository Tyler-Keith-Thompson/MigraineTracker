import DependencyInjection
import Foundation
import Mockable

/// The Health app's store, as this app reads and writes it: the seam over HealthKit's
/// `HKHealthStore`.
///
/// The headache calls are about the headache type alone, the one type the app asks to write. The
/// feature calls are about the kinds of data the app only reads for its predictions
/// (``HealthDataType``), asked for together in one sheet.
@Mockable
package protocol HealthStore: Sendable {
    /// Whether the device keeps Health data at all; an iPad without the Health app, and a Mac,
    /// don't.
    var isHealthDataAvailable: Bool { get }

    /// Whether the person has let the app write headaches.
    var headacheSharingStatus: HealthSharingStatus { get }

    /// Whether asking for access to headaches would show the person HealthKit's sheet.
    ///
    /// - Returns: Whether the request still has to be made.
    /// - Throws: ``HealthServiceError/unavailable`` when the device keeps no Health data, or
    ///   ``HealthServiceError/cannotAuthorize`` when HealthKit couldn't say.
    func headacheRequestStatus() async throws -> HealthRequestStatus

    /// Asks the person, with HealthKit's own sheet, to let the app write and read headaches; shows
    /// nothing when they have been asked already.
    ///
    /// - Throws: ``HealthServiceError/unavailable`` when the device keeps no Health data, or
    ///   ``HealthServiceError/cannotAuthorize`` when HealthKit couldn't ask.
    func requestHeadacheAuthorization() async throws

    /// Saves `sample` as a headache, replacing an earlier one of the app's with the same sync
    /// identifier and a lower sync version.
    ///
    /// - Parameter sample: The headache to save.
    /// - Throws: ``HealthServiceError/notAuthorized`` when the person hasn't let the app write
    ///   headaches, ``HealthServiceError/unavailable`` when the device keeps no Health data, or
    ///   ``HealthServiceError/cannotSave`` when HealthKit couldn't save it.
    func save(_ sample: HeadacheSample) async throws

    /// Deletes the app's own headaches with `syncIdentifier`; deleting none is no error.
    ///
    /// - Parameter syncIdentifier: The sync identifier the headaches were saved with.
    /// - Throws: ``HealthServiceError/notAuthorized`` when the person hasn't let the app write
    ///   headaches, ``HealthServiceError/unavailable`` when the device keeps no Health data, or
    ///   ``HealthServiceError/cannotDelete`` when HealthKit couldn't delete them.
    func deleteHeadaches(syncIdentifier: String) async throws

    /// The headaches from every source, this app's included, that started within `interval`, its
    /// end left out.
    ///
    /// - Parameter interval: The span of time to read; a headache that started at its start is
    ///   inside it, and one that started at its end is not.
    /// - Returns: The headaches the person lets the app read, earliest first; HealthKit gives only
    ///   the app's own when the person refused it the rest, and never says so.
    /// - Throws: ``HealthServiceError/notAuthorized`` when the person hasn't been asked yet,
    ///   ``HealthServiceError/unavailable`` when the device keeps no Health data, or
    ///   ``HealthServiceError/cannotRead`` when HealthKit couldn't read them.
    func headaches(in interval: DateInterval) async throws -> [StoredHeadache]

    /// Whether asking to read every ``HealthDataType`` would show the person HealthKit's sheet.
    ///
    /// - Returns: Whether the request still has to be made.
    /// - Throws: ``HealthServiceError/unavailable`` when the device keeps no Health data, or
    ///   ``HealthServiceError/cannotAuthorize`` when HealthKit couldn't say.
    func featureRequestStatus() async throws -> HealthRequestStatus

    /// Asks the person, with HealthKit's own sheet, to let the app read every ``HealthDataType``,
    /// each allowed or refused on its own; shows nothing when they have been asked already.
    ///
    /// - Throws: ``HealthServiceError/unavailable`` when the device keeps no Health data, or
    ///   ``HealthServiceError/cannotAuthorize`` when HealthKit couldn't ask.
    func requestFeatureAuthorization() async throws

    /// The samples of `type` that overlap `interval`: a quantity's hourly totals or means, from the
    /// hour holding the interval's start, and each record of the others.
    ///
    /// - Parameters:
    ///   - type: The kind of data to read.
    ///   - interval: The span of time to read.
    /// - Returns: The samples, in no set order; none when the person refused the kind, as HealthKit
    ///   never says so.
    /// - Throws: ``HealthServiceError/notAuthorized`` when the person hasn't been asked yet,
    ///   ``HealthServiceError/unavailable`` when the device keeps no Health data, or
    ///   ``HealthServiceError/cannotRead`` when HealthKit couldn't read them.
    func samples(of type: HealthDataType, in interval: DateInterval) async throws -> [HealthSample]
}

extension Container {
    // Cached: Apple asks an app for one HKHealthStore, kept for as long as the app runs.
    /// The Health store the Health service reads and writes.
    package static let healthServiceStore = Factory(scope: .cached) { _HealthStore() as HealthStore }
}
