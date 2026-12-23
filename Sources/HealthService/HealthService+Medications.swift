import Afluent
import Foundation
import os

extension _HealthService {
    func medicationAccess() -> any AsynchronousUnitOfWork<MedicationAccess> {
        let store = store
        return DeferredTask {
            guard store.isHealthDataAvailable else { return .unavailable }
            let medications: Set<MedicationConceptIdentifier>
            do {
                medications = try await store.sharedMedications()
            } catch HealthServiceError.unavailable {
                // A restriction HealthKit tells only once asked, as for the features.
                return .unavailable
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // HealthKit may fail a query cancelled with its task with an error of its own.
                try Task.checkCancellation()
                throw HealthServiceError.cannotRead
            }
            return medications.isEmpty ? .noneShared : .shared(count: medications.count)
        }
    }

    func requestMedicationAuthorization() -> any AsynchronousUnitOfWork<Void> {
        let store = store
        return DeferredTask {
            guard store.isHealthDataAvailable else { throw HealthServiceError.unavailable }
            try await HealthServiceError.translating(otherwise: .cannotAuthorize) {
                try await store.requestMedicationAuthorization()
            }
        }
    }
}

extension _HealthService {
    // The doses are one optional part of the Health data, read after the kinds: a failure here
    // (HealthKit's database locked during a background refresh, say) leaves them out rather than
    // throwing away the kinds already read. A restriction still empties everything, as for a kind.
    /// `samples` with the doses taken within `interval` of the medications the person shares: none
    /// read when they share none, and none read but named unread when the doses couldn't be read.
    ///
    /// - Throws: ``HealthServiceError/unavailable`` under a restriction HealthKit tells only once
    ///   asked, or `CancellationError` once cancelled.
    static func withMedicationDoses(_ samples: HealthSamples, in interval: DateInterval, from store: HealthStore) async throws -> HealthSamples {
        do {
            return samples.with(medicationDoses: try await store.takenDoses(in: interval))
        } catch HealthServiceError.unavailable {
            throw HealthServiceError.unavailable
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A store's failure once cancelled is the cancellation, not a failure to log.
            try Task.checkCancellation()
            logger.notice("Reading the medication doses failed, so they are left out: \(String(describing: error), privacy: .public)")
            return samples.withMedicationDosesUnread()
        }
    }
}

extension HealthStore {
    // HealthKit gives the app the doses of the medications the person picked and no other; the
    // check against those medications here keeps that true whatever the store gives back.
    /// The doses taken within `interval` of the medications the person shares, `nil` when they share
    /// none (the doses then never read) or HealthKit refuses the read for want of access, and what
    /// the store throws otherwise.
    fileprivate func takenDoses(in interval: DateInterval) async throws -> [MedicationDose]? {
        let medications = try await sharedMedications()
        guard !medications.isEmpty else { return nil }
        try Task.checkCancellation()
        let doses: [StoredMedicationDose]
        do {
            doses = try await medicationDoses(in: interval)
        } catch HealthServiceError.notAuthorized {
            return nil
        }
        return doses
            .latestOfEachScheduledDose
            .filter { $0.logStatus == .taken && medications.contains($0.medication) }
            .map { MedicationDose(date: $0.date, scheduleType: $0.scheduleType) }
    }

    /// The medications the person shares, none when HealthKit refuses the read for want of access,
    /// and what the store throws otherwise.
    fileprivate func sharedMedications() async throws -> Set<MedicationConceptIdentifier> {
        do {
            return Set(try await medications())
        } catch HealthServiceError.notAuthorized {
            // Never asked, as for the headaches: nothing to read.
            return []
        }
    }
}

extension [StoredMedicationDose] {
    // HealthKit's header says an undo "clears the prior status" without saying whether it changes
    // the earlier event or adds one. If it adds one, the earlier event logged as taken stays, and
    // only the dose's scheduled time and medication tie the two together, so of the events for one
    // scheduled dose only the latest is kept, a tie going to the one not taken. A dose taken as
    // needed has no scheduled time or any other identifier tying an undo to it, so each of its
    // events stands alone. Rejected: matching an undo to the taken event nearest in time (a guess
    // the SDK gives nothing for). Not yet seen on a device (MT-95): HealthKit's samples are
    // immutable, so an undo can only delete the taken event, which no read then returns, or save
    // another, which this rule settles for a scheduled dose. The debug drawer's Medication events
    // entry lists the raw events, each with its sample's identifier, for whoever first checks.
    /// The events, with all but the latest of each scheduled dose's (same medication and scheduled
    /// time) left out, in the order given.
    ///
    /// - Complexity: O(*n*) for *n* events.
    fileprivate var latestOfEachScheduledDose: [StoredMedicationDose] {
        var latest: [ScheduledDoseSlot: Int] = [:]
        for (index, dose) in zip(indices, self) {
            guard let slot = ScheduledDoseSlot(dose) else { continue }
            if let kept = latest[slot], !dose.supersedes(self[kept]) { continue }
            latest[slot] = index
        }
        return zip(indices, self).compactMap { index, dose in
            let isLatest = ScheduledDoseSlot(dose).map { latest[$0] == index } ?? true
            return isLatest ? dose : nil
        }
    }
}

extension StoredMedicationDose {
    /// Whether this event, of the same scheduled dose as `other`, stands over it: logged later, or at
    /// the same time and not as taken where `other` was.
    fileprivate func supersedes(_ other: StoredMedicationDose) -> Bool {
        if date != other.date { return date > other.date }
        return logStatus != .taken && other.logStatus == .taken
    }
}

/// One scheduled dose of one medication: the events logged for it share both.
private struct ScheduledDoseSlot: Hashable {
    let medication: MedicationConceptIdentifier
    let scheduledDate: Date

    /// The slot `dose` was logged for, or `nil` for a dose with no scheduled time.
    init?(_ dose: StoredMedicationDose) {
        guard dose.scheduleType == .schedule, let scheduledDate = dose.scheduledDate else { return nil }
        self.medication = dose.medication
        self.scheduledDate = scheduledDate
    }
}
