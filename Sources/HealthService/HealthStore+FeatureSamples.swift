import Foundation
import os

extension HealthStore {
    // One kind after another rather than all at once: the reads run in the background beside the
    // risk's other work, and a cancellation stops the rest, checked before each kind as a store
    // that doesn't check it would read every kind. A kind that fails is left out rather than failing
    // the rest, as one kind HealthKit can't read (a database locked during a background refresh)
    // says nothing of the others; a restriction still empties everything. Each kind's own status is
    // asked only until the person has answered the whole sheet: a kind added to it since leaves the
    // kinds already allowed read, rather than none until the person is asked again. Rejected:
    // reading every kind whatever the status (HealthKit asked for kinds never asked about), one
    // status for the whole sheet alone (every kind lost each time a kind joins it). A kind whose own
    // status HealthKit couldn't give counts as not asked about, unread but not named unread: it is
    // asked only while a kind joined the sheet since, and naming it would keep every model from
    // being kept until HealthKit answers.
    /// The samples of each kind of `types` in `interval` the person was asked about, the kinds
    /// HealthKit couldn't read left out and named, and what the store throws for a restriction or the
    /// sheet's status otherwise.
    func featureSamples(of types: Set<HealthDataType>, in interval: DateInterval) async throws -> HealthSamples {
        let everyKindAsked: Bool
        do {
            everyKindAsked = try await featureRequestStatus() == .unnecessary
        } catch HealthServiceError.notAuthorized {
            // Not asked yet, as featureAccess() reads it.
            everyKindAsked = false
        }
        var samples: [HealthDataType: [HealthSample]] = [:]
        var unread: Set<HealthDataType> = []
        for type in HealthDataType.allCases where types.contains(type) {
            try Task.checkCancellation()
            do {
                if !everyKindAsked, try await !wasAsked(about: type) {
                    continue
                }
                samples[type] = try await featureSamples(of: type, in: interval)
            } catch HealthServiceError.unavailable {
                throw HealthServiceError.unavailable
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A store's failure once cancelled is the cancellation, not a failure to log.
                try Task.checkCancellation()
                _HealthService.logger.notice("Reading \(type.rawValue, privacy: .public) failed, so it is left out")
                unread.insert(type)
            }
        }
        return HealthSamples(samples, unreadKinds: unread)
    }

    /// Whether the person was asked about `type`, `false` when HealthKit couldn't say, and what the
    /// store throws for a restriction or a cancellation.
    fileprivate func wasAsked(about type: HealthDataType) async throws -> Bool {
        do {
            return try await featureRequestStatus(of: type) == .unnecessary
        } catch HealthServiceError.notAuthorized {
            return false
        } catch HealthServiceError.unavailable {
            throw HealthServiceError.unavailable
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A store's failure once cancelled is the cancellation, not a failure to log.
            try Task.checkCancellation()
            _HealthService.logger.notice(
                "Whether the person was asked about \(type.rawValue, privacy: .public) couldn't be read, so it is not read"
            )
            return false
        }
    }
}

extension HealthStore {
    /// The samples of `type` in `interval`, none when HealthKit refuses the read for want of
    /// access, and what the store throws otherwise.
    fileprivate func featureSamples(of type: HealthDataType, in interval: DateInterval) async throws -> [HealthSample] {
        do {
            return try await samples(of: type, in: interval)
        } catch HealthServiceError.notAuthorized {
            // As for the headaches: a kind HealthKit says the person wasn't asked about means
            // nothing to read, as a refused one does.
            return []
        }
    }
}
