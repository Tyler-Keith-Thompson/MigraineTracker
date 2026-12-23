import Afluent
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Mockable
import Testing

// The real service over a mocked Health store.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceSaveTests {
    @Test func aLoggedMigraineIsSavedAsAHeadacheWithItsTimesSeverityAndIdentifier() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headacheSharingStatus.willReturn(.authorized)
            given(store).save(.any).willReturn()
            Container.healthServiceStore.register { store }
            let id = try #require(UUID(uuidString: "9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11"))
            let entry = MigraineEntry(
                id: id,
                start: Date(timeIntervalSince1970: 1_797_349_320),
                end: Date(timeIntervalSince1970: 1_797_356_520),
                severity: .moderate
            )
            let expected = HeadacheSample(
                start: Date(timeIntervalSince1970: 1_797_349_320),
                end: Date(timeIntervalSince1970: 1_797_356_520),
                severity: .moderate,
                syncIdentifier: "9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11",
                syncVersion: 3
            )

            let sut = Container.healthService()
            try await sut.save(entry).execute()

            verify(store).save(.value(expected)).called(.once)
        }
    }

    @Test func aMigraineNotYetOverIsSavedEndingWhereItStarts() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headacheSharingStatus.willReturn(.authorized)
            given(store).save(.any).willReturn()
            Container.healthServiceStore.register { store }
            let id = try #require(UUID(uuidString: "0C6E2A9D-1B7F-4E35-8A42-D5F1C3B9E870"))
            let entry = MigraineEntry(id: id, start: Date(timeIntervalSince1970: 1_797_349_320))
            let expected = HeadacheSample(
                start: Date(timeIntervalSince1970: 1_797_349_320),
                end: Date(timeIntervalSince1970: 1_797_349_320),
                severity: .unspecified,
                syncIdentifier: "0C6E2A9D-1B7F-4E35-8A42-D5F1C3B9E870",
                syncVersion: 1
            )

            let sut = Container.healthService()
            try await sut.save(entry).execute()

            verify(store).save(.value(expected)).called(.once)
        }
    }

    // HealthKit refuses a sample that ends before it starts, so such an entry is saved as a moment.
    @Test func aMigraineEndingBeforeItStartsIsSavedEndingWhereItStarts() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headacheSharingStatus.willReturn(.authorized)
            given(store).save(.any).willReturn()
            Container.healthServiceStore.register { store }
            let start = Date(timeIntervalSince1970: 1_797_349_320)
            let entry = MigraineEntry(id: UUID(), start: start, end: Date(timeIntervalSince1970: 1_797_349_319), severity: .mild)
            let expected = start

            let sut = Container.healthService()
            try await sut.save(entry).execute()

            verify(store).save(.matching { $0.end == expected }).called(.once)
        }
    }

    @Test(arguments: [
        (MigraineEntry.Severity?.none, HeadacheSeverity.unspecified),
        (.mild, .mild),
        (.moderate, .moderate),
        (.severe, .severe)
    ])
    func eachSeverityIsSavedAsHealthKitsOwn(severity: MigraineEntry.Severity?, expected: HeadacheSeverity) async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headacheSharingStatus.willReturn(.authorized)
            given(store).save(.any).willReturn()
            Container.healthServiceStore.register { store }
            let start = Date(timeIntervalSince1970: 1_797_349_320)
            let entry = MigraineEntry(id: UUID(), start: start, end: start.addingTimeInterval(3_600), severity: severity)

            let sut = Container.healthService()
            try await sut.save(entry).execute()

            verify(store).save(.matching { $0.severity == expected }).called(.once)
        }
    }

    // HealthKit ignores a save whose version isn't higher than the one it has, so saving an
    // unchanged entry again, as the home screen does each time it loads, changes nothing.
    @Test func savingTheSameMigraineAgainCarriesTheSameIdentifierAndVersion() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headacheSharingStatus.willReturn(.authorized)
            given(store).save(.any).willReturn()
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let expectedIdentifier = entry.id.uuidString
            let expectedVersion = 1

            let sut = Container.healthService()
            try await sut.save(entry).execute()
            try await sut.save(entry).execute()

            verify(store)
                .save(.matching { $0.syncIdentifier == expectedIdentifier && $0.syncVersion == expectedVersion }).called(2)
        }
    }

    // An end or a severity added later raises the version, so HealthKit replaces the headache.
    @Test(arguments: [
        (Date?.none, MigraineEntry.Severity?.none, 1),
        (Date(timeIntervalSince1970: 1_797_356_520), nil, 2),
        (nil, .severe, 2),
        (Date(timeIntervalSince1970: 1_797_356_520), .mild, 3)
    ])
    func theVersionIsOneForTheStartAndOneMoreForEachOfTheEndAndSeverity(
        end: Date?,
        severity: MigraineEntry.Severity?,
        expected: Int
    ) async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headacheSharingStatus.willReturn(.authorized)
            given(store).save(.any).willReturn()
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1_797_349_320), end: end, severity: severity)

            let sut = Container.healthService()
            try await sut.save(entry).execute()

            verify(store).save(.matching { $0.syncVersion == expected }).called(.once)
        }
    }

    @Test(arguments: [HealthSharingStatus.notDetermined, .denied])
    func withoutWriteAccessNothingIsSavedAndTheSaveThrowsNotAuthorized(status: HealthSharingStatus) async throws {
        await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headacheSharingStatus.willReturn(status)
            given(store).save(.any).willReturn()
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let expected = HealthServiceError.notAuthorized

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.save(entry).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
            verify(store).save(.any).called(.never)
        }
    }

    @Test func withoutHealthDataNothingIsSavedAndTheSaveThrowsUnavailable() async throws {
        await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(false)
            given(store).headacheSharingStatus.willReturn(.authorized)
            given(store).save(.any).willReturn()
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let expected = HealthServiceError.unavailable

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.save(entry).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
            verify(store).save(.any).called(.never)
        }
    }

    @Test(arguments: [HealthServiceError.notAuthorized, .unavailable, .cannotSave])
    func aSaveHealthKitRefusesThrowsWhatItSaid(failure: HealthServiceError) async throws {
        await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headacheSharingStatus.willReturn(.authorized)
            given(store).save(.any).willThrow(failure)
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let expected = failure

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.save(entry).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func aSaveThatFailsWithAnUnknownErrorThrowsCannotSave() async throws {
        struct Unknown: Error {}
        await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headacheSharingStatus.willReturn(.authorized)
            given(store).save(.any).willThrow(Unknown())
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let expected = HealthServiceError.cannotSave

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.save(entry).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func aSaveCancelledInHealthKitThrowsCancellationError() async throws {
        await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headacheSharingStatus.willReturn(.authorized)
            given(store).save(.any).willThrow(CancellationError())
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))

            let sut = Container.healthService()
            var actual: (any Error)?
            do {
                try await sut.save(entry).execute()
            } catch {
                actual = error
            }

            #expect(actual is CancellationError)
        }
    }
}
