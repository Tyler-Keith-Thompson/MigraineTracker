import Afluent
import DependencyInjection
import Foundation
import HealthService
import Mockable
import Testing

// The real service over a mocked Health store: whether the person was asked to share Health data
// for the predictions, and asking them.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceFeatureAccessTests {
    @Test(arguments: [
        (HealthRequestStatus.unnecessary, HealthFeatureAccess.requested),
        (.shouldRequest, .notRequested),
        (.unknown, .notRequested)
    ])
    func theFeaturesAreRequestedOnlyOnceHealthKitWouldShowNoSheet(status: HealthRequestStatus, expected: HealthFeatureAccess) async throws {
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
            given(store).featureRequestStatus().willReturn(status)
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            let actual = try await sut.featureAccess().execute()

            #expect(actual == expected)
        }
    }

    @Test func withoutHealthDataTheFeaturesAreUnavailableAndHealthKitIsNotConsulted() async throws {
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
            given(store).featureRequestStatus().willReturn(.unnecessary)
            Container.healthServiceStore.register { store }
            let expected = HealthFeatureAccess.unavailable

            let sut = Container.healthService()
            let actual = try await sut.featureAccess().execute()

            #expect(actual == expected)
            verify(store).featureRequestStatus().called(.never)
        }
    }

    @Test func whetherTheFeaturesWereRequestedThatHealthKitCannotSayThrowsCannotAuthorize() async throws {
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
            given(store).featureRequestStatus().willThrow(Unknown())
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.cannotAuthorize

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.featureAccess().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    // A restriction, such as Screen Time's, that HealthKit tells only once asked.
    @Test func aStoreThatSaysHealthIsUnavailableMakesTheFeaturesUnavailable() async throws {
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
            given(store).featureRequestStatus().willThrow(HealthServiceError.unavailable)
            Container.healthServiceStore.register { store }
            let expected = HealthFeatureAccess.unavailable

            let sut = Container.healthService()
            let actual = try await sut.featureAccess().execute()

            #expect(actual == expected)
        }
    }

    @Test func aStoreThatSaysThePersonWasNotAskedMakesTheFeaturesNotRequested() async throws {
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
            given(store).featureRequestStatus().willThrow(HealthServiceError.notAuthorized)
            Container.healthServiceStore.register { store }
            let expected = HealthFeatureAccess.notRequested

            let sut = Container.healthService()
            let actual = try await sut.featureAccess().execute()

            #expect(actual == expected)
        }
    }

    // The store's other errors name other calls' failures, so the check throws its own.
    @Test(arguments: [HealthServiceError.cannotRead, .cannotSave, .cannotDelete, .cannotAuthorize])
    func anyOtherErrorOfTheStoresForTheFeatureStatusThrowsCannotAuthorize(storeError: HealthServiceError) async throws {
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
            given(store).featureRequestStatus().willThrow(storeError)
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.cannotAuthorize

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.featureAccess().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func whetherTheFeaturesWereRequestedCancelledInHealthKitThrowsCancellationError() async throws {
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
            given(store).featureRequestStatus().willThrow(CancellationError())
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            var actual: (any Error)?
            do {
                _ = try await sut.featureAccess().execute()
            } catch {
                actual = error
            }

            #expect(actual is CancellationError)
        }
    }

    @Test func askingForTheFeaturesAsksHealthKitOnce() async throws {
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
            given(store).requestFeatureAuthorization().willReturn()
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            try await sut.requestFeatureAuthorization().execute()

            verify(store).requestFeatureAuthorization().called(.once)
            verify(store).requestHeadacheAuthorization().called(.never)
        }
    }

    @Test func askingForTheFeaturesWithoutHealthDataThrowsUnavailableAndAsksNothing() async throws {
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
            given(store).requestFeatureAuthorization().willReturn()
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.unavailable

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.requestFeatureAuthorization().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
            verify(store).requestFeatureAuthorization().called(.never)
        }
    }

    @Test func askingForTheFeaturesThatHealthKitCannotDoThrowsCannotAuthorize() async throws {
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
            given(store).requestFeatureAuthorization().willThrow(Unknown())
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.cannotAuthorize

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.requestFeatureAuthorization().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func askingForTheFeaturesCancelledInHealthKitThrowsCancellationError() async throws {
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
            given(store).requestFeatureAuthorization().willThrow(CancellationError())
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            var actual: (any Error)?
            do {
                try await sut.requestFeatureAuthorization().execute()
            } catch {
                actual = error
            }

            #expect(actual is CancellationError)
        }
    }
}
