import Afluent
import DependencyInjection
import Foundation
import HealthService
import Mockable
import Testing

// The real service over a mocked Health store: which medications the person shares, and asking
// them to pick.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceMedicationAccessTests {
    @Test func theAccessCountsEachMedicationThePersonSharesOnce() async throws {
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
            given(store).medications().willReturn([
                MedicationConceptIdentifier("propranolol"),
                MedicationConceptIdentifier("ibuprofen"),
                MedicationConceptIdentifier("propranolol")
            ])
            Container.healthServiceStore.register { store }
            let expected = MedicationAccess.shared(count: 2)

            let sut = Container.healthService()
            let actual = try await sut.medicationAccess().execute()

            #expect(actual == expected)
        }
    }

    @Test func oneSharedMedicationIsSharedWithACountOfOne() async throws {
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
            given(store).medications().willReturn([MedicationConceptIdentifier("propranolol")])
            Container.healthServiceStore.register { store }
            let expected = MedicationAccess.shared(count: 1)

            let sut = Container.healthService()
            let actual = try await sut.medicationAccess().execute()

            #expect(actual == expected)
        }
    }

    @Test func noMedicationSharedIsNoneShared() async throws {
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
            given(store).medications().willReturn([])
            Container.healthServiceStore.register { store }
            let expected = MedicationAccess.noneShared

            let sut = Container.healthService()
            let actual = try await sut.medicationAccess().execute()

            #expect(actual == expected)
        }
    }

    @Test func medicationsHealthKitRefusesForWantOfAccessAreNoneShared() async throws {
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
            given(store).medications().willThrow(HealthServiceError.notAuthorized)
            Container.healthServiceStore.register { store }
            let expected = MedicationAccess.noneShared

            let sut = Container.healthService()
            let actual = try await sut.medicationAccess().execute()

            #expect(actual == expected)
        }
    }

    @Test func withoutHealthDataTheMedicationsAreUnavailableAndHealthKitIsNotConsulted() async throws {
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
            given(store).isHealthDataAvailable.willReturn(false)
            given(store).medications().willReturn([MedicationConceptIdentifier("propranolol")])
            Container.healthServiceStore.register { store }
            let expected = MedicationAccess.unavailable

            let sut = Container.healthService()
            let actual = try await sut.medicationAccess().execute()

            #expect(actual == expected)
            verify(store).medications().called(.never)
        }
    }

    @Test func aRestrictionHealthKitTellsOnceAskedMakesTheMedicationsUnavailable() async throws {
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
            given(store).medications().willThrow(HealthServiceError.unavailable)
            Container.healthServiceStore.register { store }
            let expected = MedicationAccess.unavailable

            let sut = Container.healthService()
            let actual = try await sut.medicationAccess().execute()

            #expect(actual == expected)
        }
    }

    @Test(arguments: [HealthServiceError.cannotAuthorize, .cannotSave, .cannotDelete, .cannotRead])
    func anyOtherErrorOfTheStoresForTheMedicationsThrowsCannotRead(storeError: HealthServiceError) async throws {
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
            given(store).medications().willThrow(storeError)
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.cannotRead

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.medicationAccess().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func medicationsHealthKitCannotReadForAnUnknownReasonThrowCannotRead() async throws {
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
            given(store).medications().willThrow(Unknown())
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.cannotRead

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.medicationAccess().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func anAccessCheckCancelledInHealthKitThrowsCancellationError() async throws {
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
            given(store).medications().willThrow(CancellationError())
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            var actual: (any Error)?
            do {
                _ = try await sut.medicationAccess().execute()
            } catch {
                actual = error
            }

            #expect(actual is CancellationError)
        }
    }

    // Mockable's stubs are synchronous, so the stub cancels the task running the check from inside
    // the read, as a person leaving the settings would, and HealthKit then fails the query with an
    // error of its own.
    @Test func anAccessCheckWhoseTaskIsCancelledDuringTheReadThrowsCancellationErrorNotCannotRead() async throws {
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
            given(store).medications().willProduce {
                withUnsafeCurrentTask { $0?.cancel() }
                throw HealthServiceError.cannotRead
            }
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            var actual: (any Error)?
            do {
                _ = try await sut.medicationAccess().execute()
            } catch {
                actual = error
            }

            #expect(actual is CancellationError)
            #expect(actual as? HealthServiceError == nil)
        }
    }

    @Test func askingShowsHealthKitsMedicationSheetOnce() async throws {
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
            given(store).requestMedicationAuthorization().willReturn(())
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            try await sut.requestMedicationAuthorization().execute()

            verify(store).requestMedicationAuthorization().called(.once)
            verify(store).requestFeatureAuthorization().called(.never)
            verify(store).requestHeadacheAuthorization().called(.never)
        }
    }

    @Test func askingWithoutHealthDataThrowsUnavailableAndShowsNothing() async throws {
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
            given(store).requestMedicationAuthorization().willReturn(())
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.unavailable

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.requestMedicationAuthorization().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
            verify(store).requestMedicationAuthorization().called(.never)
        }
    }

    @Test(arguments: [HealthServiceError.unavailable, .cannotAuthorize])
    func theStoresErrorsInAskingAreThrownAsTheyAre(storeError: HealthServiceError) async throws {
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
            given(store).requestMedicationAuthorization().willThrow(storeError)
            Container.healthServiceStore.register { store }
            let expected = storeError

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.requestMedicationAuthorization().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func askingThatFailsForAnUnknownReasonThrowsCannotAuthorize() async throws {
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
            given(store).requestMedicationAuthorization().willThrow(Unknown())
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.cannotAuthorize

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.requestMedicationAuthorization().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func askingCancelledInHealthKitThrowsCancellationError() async throws {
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
            given(store).requestMedicationAuthorization().willThrow(CancellationError())
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            var actual: (any Error)?
            do {
                try await sut.requestMedicationAuthorization().execute()
            } catch {
                actual = error
            }

            #expect(actual is CancellationError)
        }
    }
}
