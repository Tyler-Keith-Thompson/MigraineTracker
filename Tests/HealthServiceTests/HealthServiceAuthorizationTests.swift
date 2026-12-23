import Afluent
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Mockable
import Testing

// The real service over a mocked Health store: whether the person still has to be asked, and asking.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceAuthorizationTests {
    @Test(arguments: [
        (HealthRequestStatus.shouldRequest, true),
        (.unnecessary, false),
        (.unknown, false)
    ])
    func thePersonStillHasToBeAskedOnlyWhileHealthKitWouldShowItsSheet(status: HealthRequestStatus, expected: Bool) async throws {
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
            given(store).headacheRequestStatus().willReturn(status)
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            let actual = try await sut.needsAuthorization().execute()

            #expect(actual == expected)
        }
    }

    @Test func withoutHealthDataThePersonIsNeverToBeAskedAndHealthKitIsNotConsulted() async throws {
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
            given(store).headacheRequestStatus().willReturn(.shouldRequest)
            Container.healthServiceStore.register { store }
            let expected = false

            let sut = Container.healthService()
            let actual = try await sut.needsAuthorization().execute()

            #expect(actual == expected)
            verify(store).headacheRequestStatus().called(.never)
        }
    }

    @Test func whetherToAskThatHealthKitCannotSayThrowsCannotAuthorize() async throws {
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
            given(store).headacheRequestStatus().willThrow(Unknown())
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.cannotAuthorize

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.needsAuthorization().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func askingAsksHealthKitOnce() async throws {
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
            given(store).requestHeadacheAuthorization().willReturn()
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            try await sut.requestAuthorization().execute()

            verify(store).requestHeadacheAuthorization().called(.once)
        }
    }

    @Test func withoutHealthDataAskingThrowsUnavailableAndAsksNothing() async throws {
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
            given(store).requestHeadacheAuthorization().willReturn()
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.unavailable

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.requestAuthorization().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
            verify(store).requestHeadacheAuthorization().called(.never)
        }
    }

    @Test(arguments: [HealthServiceError.unavailable, .cannotAuthorize])
    func askingThatHealthKitRefusesThrowsWhatItSaid(failure: HealthServiceError) async throws {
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
            given(store).requestHeadacheAuthorization().willThrow(failure)
            Container.healthServiceStore.register { store }
            let expected = failure

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.requestAuthorization().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func askingThatFailsWithAnUnknownErrorThrowsCannotAuthorize() async throws {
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
            given(store).requestHeadacheAuthorization().willThrow(Unknown())
            Container.healthServiceStore.register { store }
            let expected = HealthServiceError.cannotAuthorize

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                try await sut.requestAuthorization().execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }
}
