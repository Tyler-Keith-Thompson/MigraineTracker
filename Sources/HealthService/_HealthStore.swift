import Foundation

// A thin adapter over HKHealthStore, on iOS alone, where the Health app keeps its data. The
// decisions (when the app may write, what a migraine is written as, which headaches are read back)
// live in _HealthService, where the Mac tests reach them; this file only translates HealthKit's
// types and errors. What it builds for HealthKit (the sample, its metadata, the predicates) and
// reads back from it is in small package functions below, which the simulator's tests check
// without the store, since the test host has no HealthKit entitlement to call it with.
#if canImport(HealthKit) && os(iOS)
import HealthKit
import os

struct _HealthStore: HealthStore {
    private static let logger = Logger(subsystem: "HealthService", category: "_HealthStore")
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

    /// The result of `body`, with HealthKit's errors translated into the service's and cancellation
    /// left as it is.
    private func translating<T>(otherwise fallback: HealthServiceError, _ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw HealthServiceError(error, otherwise: fallback, logger: Self.logger)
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
}
#endif
