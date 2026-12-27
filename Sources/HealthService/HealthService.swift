import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import os

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a HealthServiceError or, once cancelled, CancellationError.
/// The person's migraines and headaches in Apple Health: each one written as a headache with its time
/// and severity, removed when it is deleted, and the headaches other apps logged there read back;
/// and the Health data the predictions may learn from (``HealthDataType``), read once the person
/// was asked, with the doses taken of the medications they pick. Other kinds of pain are never
/// written to Health or removed from it, and neither is a medication or a dose.
///
/// Everything here is optional. On a device without Health data, or when the person says no, each
/// call throws or reads nothing, and the migraine log on the device works the same.
@Mockable
public protocol HealthService: Sendable {
    /// Whether the person still has to be asked to let the app write and read headaches, as work
    /// that runs when it is executed.
    ///
    /// - Returns: Work that yields `true` when asking would show HealthKit's sheet, and `false`
    ///   once the person has answered it, when HealthKit can't say, or when the device keeps no
    ///   Health data; it throws ``HealthServiceError/cannotAuthorize`` when HealthKit couldn't
    ///   answer, or `CancellationError` when it was cancelled.
    func needsAuthorization() -> any AsynchronousUnitOfWork<Bool>

    /// Asks the person, with HealthKit's own sheet, to let the app write headaches and read them,
    /// as work that runs when it is executed. A person asked already is shown nothing.
    ///
    /// - Returns: Work that ends once the person has answered, and throws
    ///   ``HealthServiceError/unavailable`` when the device keeps no Health data,
    ///   ``HealthServiceError/cannotAuthorize`` when HealthKit couldn't ask, or `CancellationError`
    ///   when it was cancelled. It doesn't say what the person answered: HealthKit never tells an
    ///   app whether it may read.
    func requestAuthorization() -> any AsynchronousUnitOfWork<Void>

    /// Writes `entry` to Health as a headache, as work that runs when it is executed, when it is a
    /// migraine or a headache; an entry of another kind writes nothing and throws nothing, since
    /// Health has no record of its own for it (``/MigraineLog/PainKind/isHeadache``).
    ///
    /// The headache starts when the migraine did, ends when it ended, or at its start while it
    /// hasn't, and has its severity, or none when the person didn't give one. It carries the
    /// entry's identifier, so writing the same entry again leaves one headache rather than adding
    /// a second: an unchanged entry changes nothing, and one whose end or severity was added since
    /// replaces it.
    ///
    /// - Parameter entry: The migraine to write.
    /// - Returns: Work that writes the headache, and throws ``HealthServiceError/unavailable`` when
    ///   the device keeps no Health data, ``HealthServiceError/notAuthorized`` when the person hasn't
    ///   let the app write headaches, ``HealthServiceError/cannotSave`` when HealthKit couldn't save
    ///   it, or `CancellationError` when it was cancelled.
    func save(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void>

    /// Removes the headache written for `entry` from Health, as work that runs when it is executed.
    /// An entry never written removes nothing, without an error, and an entry of a kind Health
    /// doesn't record (``/MigraineLog/PainKind/isHeadache``) asks Health for nothing at all.
    ///
    /// - Parameter entry: The migraine whose headache to remove.
    /// - Returns: Work that removes the headache, and throws ``HealthServiceError/unavailable`` when
    ///   the device keeps no Health data, ``HealthServiceError/notAuthorized`` when the person hasn't
    ///   let the app write headaches, ``HealthServiceError/cannotDelete`` when HealthKit couldn't
    ///   delete it, or `CancellationError` when it was cancelled.
    func delete(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void>

    /// The headaches other apps logged in Health that started within `interval`, as work that runs
    /// when it is executed.
    ///
    /// The headaches this app wrote are left out, so a migraine in the log is never counted twice,
    /// and so are records that the person had no headache.
    ///
    /// - Parameter interval: The span of time to read; a headache that started at its start or its
    ///   end is inside it.
    /// - Returns: Work that yields the headaches earliest first, and throws
    ///   ``HealthServiceError/unavailable`` when the device keeps no Health data,
    ///   ``HealthServiceError/cannotRead`` when HealthKit couldn't read them, or `CancellationError`
    ///   when it was cancelled. HealthKit never tells an app it may not read, so a person who
    ///   refused, or who hasn't been asked yet, gets none.
    func headaches(in interval: DateInterval) -> any AsynchronousUnitOfWork<[Headache]>

    /// Whether the person has been asked to let the app read Health data for its predictions, as
    /// work that runs when it is executed.
    ///
    /// - Returns: Work that yields ``HealthFeatureAccess/unavailable`` when the device keeps no
    ///   Health data or a restriction keeps the app from it, ``HealthFeatureAccess/requested`` once
    ///   the person has answered HealthKit's sheet for every ``HealthDataType``, and
    ///   ``HealthFeatureAccess/notRequested`` otherwise, a kind added to the sheet since included; it
    ///   throws ``HealthServiceError/cannotAuthorize`` when HealthKit couldn't answer, or
    ///   `CancellationError` when it was cancelled.
    func featureAccess() -> any AsynchronousUnitOfWork<HealthFeatureAccess>

    /// Asks the person, with HealthKit's own sheet, to let the app read every ``HealthDataType`` for
    /// its predictions, as work that runs when it is executed. The person allows or refuses each
    /// kind on its own; a person asked already about every kind is shown nothing, and one asked
    /// about some is asked about the rest.
    ///
    /// - Returns: Work that ends once the person has answered, and throws
    ///   ``HealthServiceError/unavailable`` when the device keeps no Health data,
    ///   ``HealthServiceError/cannotAuthorize`` when HealthKit couldn't ask, or `CancellationError`
    ///   when it was cancelled. It doesn't say what the person answered: HealthKit never tells an
    ///   app whether it may read.
    func requestFeatureAuthorization() -> any AsynchronousUnitOfWork<Void>

    /// The samples of every ``HealthDataType`` that overlap `interval`, and the doses taken then of
    /// the medications the person shares, as work that runs when it is executed.
    ///
    /// A kind is read only once the person has been asked about it: every kind once
    /// ``featureAccess()`` says ``HealthFeatureAccess/requested``, and before that each kind an
    /// earlier sheet asked about, so a kind added since leaves the others as they were; a kind never
    /// asked about has no samples and HealthKit is asked for none, as has one whose status HealthKit
    /// couldn't give. A kind the person refused has no samples, as HealthKit gives none and never
    /// says why. A kind HealthKit couldn't read has none either, and is named in
    /// ``HealthSamples/unreadKinds``, while the others are read. The doses are read only of the medications the person picked
    /// (``requestMedicationAuthorization()``), and only those logged as taken: a dose skipped, a
    /// reminder unanswered or snoozed and a log undone are left out, and of the events logged for
    /// one reminder only the latest counts. ``HealthSamples/medicationDoses`` is `nil` when the
    /// doses weren't read: the person shares no medication, or HealthKit couldn't read them, which
    /// leaves the kinds as read and sets ``HealthSamples/medicationDosesUnread``. While the person
    /// turned the app's use of their Health data off (``HealthUsePreference``), no kind is read and
    /// none is named unread; while they turned the medications off (``MedicationUsePreference``), the
    /// doses aren't read, `nil` and not named unread. On a device without Health data, and under a restriction that
    /// keeps the app from Health, there are no samples and no doses. Each kind is read in turn,
    /// then the medications, and a cancellation stops the reads before the next.
    ///
    /// - Parameter interval: The span of time to read.
    /// - Returns: Work that yields the samples and doses, and throws
    ///   ``HealthServiceError/cannotRead`` when HealthKit couldn't say whether the person was asked
    ///   for the sheet's kinds, or `CancellationError` when it was cancelled.
    func healthSamples(in interval: DateInterval) -> any AsynchronousUnitOfWork<HealthSamples>

    /// The samples of each kind in `types` alone that overlap `interval`, as work that runs when it is
    /// executed, for a reader that needs a few kinds, such as a chart.
    ///
    /// Each kind is read by the rules of ``healthSamples(in:)``: only once the person has been asked
    /// about it, a refused kind with no samples, one HealthKit couldn't read named in
    /// ``HealthSamples/unreadKinds`` while the others are read, none while the person turned the app's
    /// use of their Health data off (``HealthUsePreference``) as the work runs, and a cancellation
    /// stopping the reads before the next. HealthKit is asked for no other kind, and for no
    /// medication: ``HealthSamples/medicationDoses`` is `nil` and not named unread.
    ///
    /// - Parameters:
    ///   - types: The kinds to read; none reads nothing.
    ///   - interval: The span of time to read.
    /// - Returns: Work that yields the samples, and throws ``HealthServiceError/cannotRead`` when
    ///   HealthKit couldn't say whether the person was asked for the sheet's kinds, or
    ///   `CancellationError` when it was cancelled.
    func healthSamples(of types: Set<HealthDataType>, in interval: DateInterval) -> any AsynchronousUnitOfWork<HealthSamples>

    /// Which of their medications the person lets the app read the doses of, as work that runs when
    /// it is executed.
    ///
    /// - Returns: Work that yields ``MedicationAccess/unavailable`` when the device keeps no Health
    ///   data or a restriction keeps the app from it, ``MedicationAccess/shared(count:)`` with how
    ///   many medications the person picked, and ``MedicationAccess/noneShared`` when they picked
    ///   none or weren't asked yet; it throws ``HealthServiceError/cannotRead`` when HealthKit
    ///   couldn't read them, or `CancellationError` when it was cancelled.
    func medicationAccess() -> any AsynchronousUnitOfWork<MedicationAccess>

    /// Asks the person, with HealthKit's own sheet, which of their medications the app may read the
    /// doses of for its predictions, as work that runs when it is executed. HealthKit asks about
    /// each medication once: the sheet shows while Health holds one the person hasn't decided on, or
    /// holds no medication at all; otherwise the work ends within hundredths of a second without it, and the person changes
    /// which in the Health app. The app never writes a medication or a dose.
    ///
    /// - Returns: Work that ends once the person has answered, or at once when the sheet doesn't show, and
    ///   throws
    ///   ``HealthServiceError/unavailable`` when the device keeps no Health data,
    ///   ``HealthServiceError/cannotAuthorize`` when HealthKit couldn't ask, or `CancellationError`
    ///   when it was cancelled. ``medicationAccess()`` says what the person picked.
    func requestMedicationAuthorization() -> any AsynchronousUnitOfWork<Void>
}

struct _HealthService: HealthService {
    // Internal rather than private: the medications' extension, in a file of its own, logs too.
    static let logger = Logger(subsystem: "HealthService", category: "_HealthService")
    @ConstructorInjected(Container.healthServiceStore) var store: HealthStore
    @ConstructorInjected(Container.healthUsePreference) private var healthUse: HealthUsePreference
    @ConstructorInjected(Container.medicationUsePreference) private var medicationUse: MedicationUsePreference

    func needsAuthorization() -> any AsynchronousUnitOfWork<Bool> {
        let store = store
        return DeferredTask {
            guard store.isHealthDataAvailable else { return false }
            let status = try await HealthServiceError.translating(otherwise: .cannotAuthorize) {
                try await store.headacheRequestStatus()
            }
            return status == .shouldRequest
        }
    }

    func requestAuthorization() -> any AsynchronousUnitOfWork<Void> {
        let store = store
        return DeferredTask {
            guard store.isHealthDataAvailable else { throw HealthServiceError.unavailable }
            try await HealthServiceError.translating(otherwise: .cannotAuthorize) {
                try await store.requestHeadacheAuthorization()
            }
        }
    }

    // Checked before Health's own checks, so an entry Health never gets can't fail for want of access.
    func save(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void> {
        let store = store
        return DeferredTask {
            guard entry.kind.isHeadache else { return }
            try store.checkWriting()
            let sample = HeadacheSample(entry)
            try await HealthServiceError.translating(otherwise: .cannotSave) {
                try await store.save(sample)
            }
        }
    }

    func delete(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void> {
        let store = store
        return DeferredTask {
            guard entry.kind.isHeadache else { return }
            try store.checkWriting()
            try await HealthServiceError.translating(otherwise: .cannotDelete) {
                try await store.deleteHeadaches(syncIdentifier: entry.id.uuidString)
            }
        }
    }

    func headaches(in interval: DateInterval) -> any AsynchronousUnitOfWork<[Headache]> {
        let store = store
        return DeferredTask {
            guard store.isHealthDataAvailable else { throw HealthServiceError.unavailable }
            let stored: [StoredHeadache]
            do {
                stored = try await HealthServiceError.translating(otherwise: .cannotRead) {
                    try await store.headaches(in: interval.includingItsEnd)
                }
            } catch HealthServiceError.notAuthorized {
                // HealthKit refuses a read of a type the person was never asked about, where it
                // gives a person who refused an empty answer; both mean nothing to read.
                return []
            }
            return stored
                .filter { !$0.isFromThisApp && interval.contains($0.start) }
                .compactMap(Headache.init)
                .sorted { $0.start < $1.start }
        }
    }

    func featureAccess() -> any AsynchronousUnitOfWork<HealthFeatureAccess> {
        let store = store
        return DeferredTask {
            guard store.isHealthDataAvailable else { return .unavailable }
            // The store's other errors name other calls' failures, so the check throws its own.
            let status: HealthRequestStatus
            do {
                status = try await store.featureRequestStatus()
            } catch HealthServiceError.unavailable {
                // A restriction, such as Screen Time's, that HealthKit tells only once asked.
                return .unavailable
            } catch HealthServiceError.notAuthorized {
                return .notRequested
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw HealthServiceError.cannotAuthorize
            }
            return status == .unnecessary ? .requested : .notRequested
        }
    }

    func requestFeatureAuthorization() -> any AsynchronousUnitOfWork<Void> {
        let store = store
        return DeferredTask {
            guard store.isHealthDataAvailable else { throw HealthServiceError.unavailable }
            try await HealthServiceError.translating(otherwise: .cannotAuthorize) {
                try await store.requestFeatureAuthorization()
            }
        }
    }

    // Each switch read as the work runs rather than as it is built, so a read built before the person
    // turned one off reads nothing of it once it runs. A switch that is off reads as nothing shared
    // rather than as a failed read: the samples empty with no kind unread and the doses nil and not
    // unread, so a model fitted without them is kept, as one fitted for a person who shares nothing
    // is, and isn't fitted again at every risk.
    func healthSamples(in interval: DateInterval) -> any AsynchronousUnitOfWork<HealthSamples> {
        reading(Set(HealthDataType.allCases), in: interval, medicationUse: medicationUse)
    }

    func healthSamples(of types: Set<HealthDataType>, in interval: DateInterval) -> any AsynchronousUnitOfWork<HealthSamples> {
        reading(types, in: interval, medicationUse: nil)
    }

    /// The work both reads of the samples are: `types` in `interval`, and the doses while
    /// `medicationUse` is on, never without it.
    private func reading(
        _ types: Set<HealthDataType>,
        in interval: DateInterval,
        medicationUse: MedicationUsePreference?
    ) -> any AsynchronousUnitOfWork<HealthSamples> {
        let store = store
        let healthUse = healthUse
        return DeferredTask {
            guard store.isHealthDataAvailable else { return HealthSamples() }
            // As for the check above, the read throws its own error for any other of the store's.
            do {
                let samples = healthUse.isOn ? try await store.featureSamples(of: types, in: interval) : HealthSamples()
                try Task.checkCancellation()
                guard medicationUse?.isOn == true else { return samples }
                return try await Self.withMedicationDoses(samples, in: interval, from: store)
            } catch HealthServiceError.unavailable {
                // A restriction HealthKit tells only once asked: no Health data, as without the store.
                return HealthSamples()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw HealthServiceError.cannotRead
            }
        }
    }
}

extension HealthStore {
    /// Throws unless the app may write headaches: ``HealthServiceError/unavailable`` without Health
    /// data, ``HealthServiceError/notAuthorized`` until the person lets it.
    fileprivate func checkWriting() throws {
        guard isHealthDataAvailable else { throw HealthServiceError.unavailable }
        guard headacheSharingStatus == .authorized else { throw HealthServiceError.notAuthorized }
    }
}

extension HealthServiceError {
    /// The result of `body`, with what it throws translated: the store's own errors and
    /// cancellation as they are, anything else as `fallback`.
    static func translating<T>(
        otherwise fallback: HealthServiceError,
        _ body: () async throws -> T
    ) async throws -> T {
        do {
            return try await body()
        } catch let error as HealthServiceError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw fallback
        }
    }
}

extension DateInterval {
    // The store reads a half-open span, as HealthKit's sample predicate does, and the service
    // promises both ends: a second past the end takes in a headache that started at it, and the
    // service's own filter drops what started in that extra second.
    /// The span the store is asked for so that a headache starting at this interval's end is in it.
    fileprivate var includingItsEnd: DateInterval {
        DateInterval(start: start, end: end.addingTimeInterval(1))
    }
}

extension HeadacheSample {
    // The version comes from what the entry holds rather than when it is saved, so writing the same
    // entry again, as Home does for every migraine each time it loads, is a save HealthKit ignores,
    // and an end or a severity added later is a higher version that replaces the headache. A value
    // already given that changes (a severity raised from mild to severe) keeps the version, so an
    // editor of past entries needs a version kept on the entry itself.
    /// The headache `entry` records, versioned by how much of it is known: 1 for its start alone,
    /// and one more for each of its end and its severity.
    fileprivate init(_ entry: MigraineEntry) {
        self.init(
            start: entry.start,
            // HealthKit refuses a sample that ends before it starts; an open migraine is a moment
            // until its end is logged and the entry saved again.
            end: max(entry.end ?? entry.start, entry.start),
            severity: HeadacheSeverity(entry.severity),
            syncIdentifier: entry.id.uuidString,
            syncVersion: 1 + (entry.end == nil ? 0 : 1) + (entry.severity == nil ? 0 : 1)
        )
    }
}

extension HeadacheSeverity {
    /// The severity a migraine's `severity` is written as: unspecified when the person gave none.
    fileprivate init(_ severity: MigraineEntry.Severity?) {
        switch severity {
        case nil: self = .unspecified
        case .mild: self = .mild
        case .moderate: self = .moderate
        case .severe: self = .severe
        }
    }
}

extension Container {
    // Unique: the service holds nothing but its store and its switches, each cached on its own
    // factory.
    /// The Health service every screen resolves.
    ///
    /// Tests register a `MockHealthService`.
    public static let healthService = Factory { _HealthService() as HealthService }
}
