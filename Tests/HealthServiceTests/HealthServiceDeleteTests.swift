import Afluent
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Mockable
import Testing

// The real service over a mocked Health store.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceDeleteTests {
    @Test func deletingAMigraineDeletesTheHeadachesSavedWithItsIdentifier() async throws {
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
            given(store).deleteHeadaches(syncIdentifier: .any).willReturn()
            Container.healthServiceStore.register { store }
            let id = try #require(UUID(uuidString: "9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11"))
            let entry = MigraineEntry(id: id, start: Date(timeIntervalSince1970: 1_797_349_320))
            let expected = "9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11"

            let sut = Container.healthService()
            try await sut.delete(entry).execute()

            verify(store).deleteHeadaches(syncIdentifier: .value(expected)).called(.once)
        }
    }

    @Test(arguments: [HealthSharingStatus.notDetermined, .denied])
    func withoutWriteAccessNothingIsDeletedAndTheDeletionThrowsNotAuthorized(status: HealthSharingStatus) async throws {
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
            given(store).deleteHeadaches(syncIdentifier: .any).willReturn()
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let expected = HealthServiceError.notAuthorized

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.delete(entry).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
            verify(store).deleteHeadaches(syncIdentifier: .any).called(.never)
        }
    }

    @Test func withoutHealthDataNothingIsDeletedAndTheDeletionThrowsUnavailable() async throws {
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
            given(store).deleteHeadaches(syncIdentifier: .any).willReturn()
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let expected = HealthServiceError.unavailable

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.delete(entry).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
            verify(store).deleteHeadaches(syncIdentifier: .any).called(.never)
        }
    }

    @Test(arguments: [HealthServiceError.notAuthorized, .unavailable, .cannotDelete])
    func aDeletionHealthKitRefusesThrowsWhatItSaid(failure: HealthServiceError) async throws {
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
            given(store).deleteHeadaches(syncIdentifier: .any).willThrow(failure)
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let expected = failure

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.delete(entry).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func aDeletionThatFailsWithAnUnknownErrorThrowsCannotDelete() async throws {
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
            given(store).deleteHeadaches(syncIdentifier: .any).willThrow(Unknown())
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let expected = HealthServiceError.cannotDelete

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.delete(entry).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }
}
