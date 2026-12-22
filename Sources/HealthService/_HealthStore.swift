import Foundation

// A thin adapter over HKHealthStore, on iOS alone, where the Health app keeps its data. The
// decisions (when the app may write, what a migraine is written as, which headaches are read back)
// live in _HealthService, where the Mac tests reach them; this file only translates HealthKit's
// types and errors. What it builds for HealthKit (the sample, its metadata, the predicates) and
// reads back from it is in small package functions below and in HealthDataType+HealthKit.swift,
// which the simulator's tests check without the store, since the test host has no HealthKit
// entitlement to call it with.
#if canImport(HealthKit) && os(iOS)
import HealthKit
import os

struct _HealthStore: HealthStore {
    // Fileprivate so the error translation below logs under the store's name.
    fileprivate static let logger = Logger(subsystem: "HealthService", category: "_HealthStore")
    private static let headache = HKCategoryType(.headache)
    private let store = HKHealthStore()

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    var headacheSharingStatus: HealthSharingStatus {
        HealthSharingStatus(store.authorizationStatus(for: Self.headache))
    }

    func headacheRequestStatus() async throws -> HealthRequestStatus {
        try await translating(otherwise: .cannotAuthorize) {
            HealthRequestStatus(try await store.statusForAuthorizationRequest(toShare: [Self.headache], read: [Self.headache]))
        }
    }

    func requestHeadacheAuthorization() async throws {
        try await translating(otherwise: .cannotAuthorize) {
            try await store.requestAuthorization(toShare: [Self.headache], read: [Self.headache])
        }
    }

    func save(_ sample: HeadacheSample) async throws {
        let object = HKCategorySample.headache(sample)
        try await translating(otherwise: .cannotSave) {
            try await store.save(object)
        }
    }

    func deleteHeadaches(syncIdentifier: String) async throws {
        // The app's own alone: another app's sample can't carry the same identifier by chance, but
        // nothing here should reach past what the app wrote.
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            NSPredicate.headaches(syncIdentifier: syncIdentifier)
        ])
        let store = store
        try await translating(otherwise: .cannotDelete) {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                store.deleteObjects(of: Self.headache, predicate: predicate) { _, _, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                }
            }
        }
    }

    func headaches(in interval: DateInterval) async throws -> [StoredHeadache] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [
                .categorySample(
                    type: Self.headache,
                    predicate: NSPredicate.headaches(startedIn: interval)
                )
            ],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let app = HKSource.default().bundleIdentifier
        return try await translating(otherwise: .cannotRead) {
            try await descriptor.result(for: store).map { sample in
                StoredHeadache(sample, sourceBundleIdentifier: sample.sourceRevision.source.bundleIdentifier, app: app)
            }
        }
    }

    func featureRequestStatus() async throws -> HealthRequestStatus {
        try await translating(otherwise: .cannotAuthorize) {
            HealthRequestStatus(try await store.statusForAuthorizationRequest(toShare: [], read: Self.featureTypes))
        }
    }

    func featureRequestStatus(of type: HealthDataType) async throws -> HealthRequestStatus {
        try await translating(otherwise: .cannotAuthorize) {
            HealthRequestStatus(try await store.statusForAuthorizationRequest(toShare: [], read: [type.objectType]))
        }
    }

    func requestFeatureAuthorization() async throws {
        try await translating(otherwise: .cannotAuthorize) {
            try await store.requestAuthorization(toShare: [], read: Self.featureTypes)
        }
    }

    func samples(of type: HealthDataType, in interval: DateInterval) async throws -> [HealthSample] {
        let predicate = NSPredicate.samples(overlapping: interval)
        let store = store
        return try await translating(otherwise: .cannotRead) {
            switch type.reading {
            case let .quantity(identifier, unit, options):
                // Hourly from the whole hour at or before the start, so every bucket is a whole
                // hour of UTC, as the training set's hours are.
                let descriptor = HKStatisticsCollectionQueryDescriptor(
                    predicate: .quantitySample(type: HKQuantityType(identifier), predicate: predicate),
                    options: options,
                    anchorDate: Date(timeIntervalSince1970: (interval.start.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600),
                    intervalComponents: DateComponents(hour: 1)
                )
                return try await descriptor.result(for: store).statistics().compactMap { statistics in
                    HealthSample(statistics, of: type, unit: unit, options: options)
                }
            case .category(let identifier):
                let descriptor = HKSampleQueryDescriptor(
                    predicates: [.categorySample(type: HKCategoryType(identifier), predicate: predicate)],
                    sortDescriptors: []
                )
                return try await descriptor.result(for: store).compactMap { HealthSample($0, of: type) }
            case .stateOfMind:
                let descriptor = HKSampleQueryDescriptor(predicates: [.stateOfMind(predicate)], sortDescriptors: [])
                return try await descriptor.result(for: store).map { HealthSample($0) }
            }
        }
    }

    // Medications are authorized one by one in a sheet of their own (requestPerObjectReadAuthorization),
    // never in the feature sheet's set, and their doses come with them: HealthKit lets the app read
    // the dose events of the medications the person picks and of no other.
    func requestMedicationAuthorization() async throws {
        try await translating(otherwise: .cannotAuthorize) {
            try await store.requestPerObjectReadAuthorization(for: HKObjectType.userAnnotatedMedicationType(), predicate: nil)
        }
    }

    func medications() async throws -> [MedicationConceptIdentifier] {
        try await translating(otherwise: .cannotRead) {
            try await HKUserAnnotatedMedicationQueryDescriptor().result(for: store).map { medication in
                MedicationConceptIdentifier(medication.medication.identifier)
            }
        }
    }

    func medicationDoses(in interval: DateInterval) async throws -> [StoredMedicationDose] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.sample(type: HKObjectType.medicationDoseEventType(), predicate: NSPredicate.samples(overlapping: interval))],
            sortDescriptors: []
        )
        return try await translating(otherwise: .cannotRead) {
            try await descriptor.result(for: store).compactMap { sample in
                (sample as? HKMedicationDoseEvent).map(StoredMedicationDose.init)
            }
        }
    }

    /// Every kind the predictions may read, asked for together.
    private static let featureTypes = Set(HealthDataType.allCases.map(\.objectType))

    /// The result of `body`, with HealthKit's errors translated into the service's and cancellation
    /// as `CancellationError`.
    private func translating<T>(otherwise fallback: HealthServiceError, _ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch {
            throw HealthServiceError.translating(healthKitError: error, otherwise: fallback)
        }
    }
}

extension HealthServiceError {
    // A query cancelled with its task throws Foundation's user-cancelled error rather than Swift's,
    // and a caller that stops on CancellationError would otherwise read it as a failure to log.
    /// What the store throws for `error`, which HealthKit threw: `CancellationError` for a
    /// cancellation, Swift's or Foundation's (`CocoaError.userCancelled`), and otherwise the
    /// service's error HealthKit's means, `fallback` for one it doesn't know.
    ///
    /// - Parameters:
    ///   - error: What HealthKit threw.
    ///   - fallback: The error for a failure HealthKit's codes don't name.
    /// - Returns: The error to throw.
    package static func translating(healthKitError error: any Error, otherwise fallback: HealthServiceError) -> any Error {
        switch error {
        case is CancellationError:
            return CancellationError()
        case let error as CocoaError where error.code == .userCancelled:
            return CancellationError()
        default:
            return HealthServiceError(error, otherwise: fallback, logger: _HealthStore.logger)
        }
    }
}

extension HKCategorySample {
    /// The headache sample HealthKit saves for `sample`: its times, its severity as HealthKit's
    /// value, and its sync identifier and version, entered by the person.
    ///
    /// - Parameter sample: The headache to save.
    /// - Returns: The sample, not yet saved.
    package static func headache(_ sample: HeadacheSample) -> HKCategorySample {
        HKCategorySample(
            type: HKCategoryType(.headache),
            value: HKCategoryValueSeverity(sample.severity).rawValue,
            start: sample.start,
            end: sample.end,
            metadata: [
                HKMetadataKeySyncIdentifier: sample.syncIdentifier,
                HKMetadataKeySyncVersion: sample.syncVersion,
                HKMetadataKeyWasUserEntered: true
            ]
        )
    }
}

extension NSPredicate {
    /// The samples saved with `syncIdentifier`, from any source.
    ///
    /// - Parameter syncIdentifier: The sync identifier the samples were saved with.
    /// - Returns: The predicate a deletion matches samples with, beside this app's source.
    package static func headaches(syncIdentifier: String) -> NSPredicate {
        HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [syncIdentifier])
    }

    /// The samples that started within `interval`: at its start or after, and before its end.
    ///
    /// - Parameter interval: The span of time to read.
    /// - Returns: The predicate a read matches samples with.
    package static func headaches(startedIn interval: DateInterval) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
    }
}

extension StoredHeadache {
    /// The headache HealthKit's `sample` records.
    ///
    /// - Parameters:
    ///   - sample: The headache sample HealthKit gave back.
    ///   - sourceBundleIdentifier: The bundle identifier of the app that saved it.
    ///   - app: This app's bundle identifier.
    package init(_ sample: HKCategorySample, sourceBundleIdentifier: String, app: String) {
        self.init(
            start: sample.startDate,
            end: sample.endDate,
            severity: HeadacheSeverity(HKCategoryValueSeverity(rawValue: sample.value)),
            isFromThisApp: sourceBundleIdentifier == app
        )
    }
}

extension HealthSharingStatus {
    /// The status HealthKit's `status` means.
    fileprivate init(_ status: HKAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .sharingDenied: self = .denied
        case .sharingAuthorized: self = .authorized
        // A status a later SDK adds: treated as no access, so the app writes nothing.
        @unknown default: self = .denied
        }
    }
}

extension HealthRequestStatus {
    /// The status HealthKit's `status` means.
    fileprivate init(_ status: HKAuthorizationRequestStatus) {
        switch status {
        case .unknown: self = .unknown
        case .shouldRequest: self = .shouldRequest
        case .unnecessary: self = .unnecessary
        // A status a later SDK adds: the app asks nothing.
        @unknown default: self = .unknown
        }
    }
}

extension HKCategoryValueSeverity {
    /// HealthKit's value for `severity`.
    fileprivate init(_ severity: HeadacheSeverity) {
        switch severity {
        case .unspecified: self = .unspecified
        case .notPresent: self = .notPresent
        case .mild: self = .mild
        case .moderate: self = .moderate
        case .severe: self = .severe
        }
    }
}

extension HeadacheSeverity {
    /// The severity HealthKit's `value` means; a value no SDK knows yet counts as unspecified.
    fileprivate init(_ value: HKCategoryValueSeverity?) {
        switch value {
        case .unspecified, nil: self = .unspecified
        case .notPresent: self = .notPresent
        case .mild: self = .mild
        case .moderate: self = .moderate
        case .severe: self = .severe
        @unknown default: self = .unspecified
        }
    }
}

extension HealthServiceError {
    /// The error HealthKit's `error` means: no Health data or a restriction is `unavailable`,
    /// refused or undecided access is `notAuthorized`, and anything else is `fallback`.
    fileprivate init(_ error: any Error, otherwise fallback: HealthServiceError, logger: Logger) {
        let error = error as NSError
        guard error.domain == HKError.errorDomain, let code = HKError.Code(rawValue: error.code) else {
            logger.error("HealthKit failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            self = fallback
            return
        }
        switch code {
        case .errorHealthDataUnavailable, .errorHealthDataRestricted:
            self = .unavailable
        case .errorAuthorizationDenied, .errorAuthorizationNotDetermined:
            self = .notAuthorized
        default:
            logger.error("HealthKit failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            self = fallback
        }
    }
}
#else
// Where there is no Health app (macOS, Linux): no Health data, so the service writes and reads
// nothing and asks nothing.
struct _HealthStore: HealthStore {
    var isHealthDataAvailable: Bool { false }

    var headacheSharingStatus: HealthSharingStatus { .notDetermined }

    func headacheRequestStatus() async throws -> HealthRequestStatus {
        throw HealthServiceError.unavailable
    }

    func requestHeadacheAuthorization() async throws {
        throw HealthServiceError.unavailable
    }

    func save(_ sample: HeadacheSample) async throws {
        throw HealthServiceError.unavailable
    }

    func deleteHeadaches(syncIdentifier: String) async throws {
        throw HealthServiceError.unavailable
    }

    func headaches(in interval: DateInterval) async throws -> [StoredHeadache] {
        throw HealthServiceError.unavailable
    }

    func featureRequestStatus() async throws -> HealthRequestStatus {
        throw HealthServiceError.unavailable
    }

    func featureRequestStatus(of type: HealthDataType) async throws -> HealthRequestStatus {
        throw HealthServiceError.unavailable
    }

    func requestFeatureAuthorization() async throws {
        throw HealthServiceError.unavailable
    }

    func samples(of type: HealthDataType, in interval: DateInterval) async throws -> [HealthSample] {
        throw HealthServiceError.unavailable
    }

    func requestMedicationAuthorization() async throws {
        throw HealthServiceError.unavailable
    }

    func medications() async throws -> [MedicationConceptIdentifier] {
        throw HealthServiceError.unavailable
    }

    func medicationDoses(in interval: DateInterval) async throws -> [StoredMedicationDose] {
        throw HealthServiceError.unavailable
    }
}
#endif
