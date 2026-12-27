import Afluent
import DependencyInjection
import Foundation
import HealthService
import Mockable
import Testing

// The real service over a mocked Health store: a read of a few kinds, as a chart asks for its own. The
// rules of a read of every kind (HealthServiceSamplesTests, HealthServiceUseTests) hold, HealthKit is
// asked for no other kind and no medication is read, though the person shares one with doses logged.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceFewKindsTests {
    @Test func onlyTheKindsAskedForAreReadAndNoMedicationIs() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let use = MockHealthUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            Container.medicationUsePreference.register {
                let use = MockMedicationUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let night = [HealthSample(start: Date(timeIntervalSince1970: 1_797_310_000), end: Date(timeIntervalSince1970: 1_797_330_000), value: 1)]
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn(night)
            Container.healthServiceStore.register { store }
            let expected = HealthSamples([.sleep: night, .heartRateVariability: night])

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(of: [.sleep, .heartRateVariability], in: interval).execute()

            #expect(actual == expected)
            #expect(actual.medicationDoses == nil)
            #expect(!actual.medicationDosesUnread)
            verify(store).samples(of: .value(.sleep), in: .value(interval)).called(.once)
            verify(store).samples(of: .value(.heartRateVariability), in: .value(interval)).called(.once)
            verify(store).samples(of: .any, in: .any).called(.exactly(2))
            verify(store).medications().called(.never)
            verify(store).medicationDoses(in: .any).called(.never)
        }
    }

    @Test func noKindsReadNothing() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let use = MockHealthUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            Container.medicationUsePreference.register {
                let use = MockMedicationUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let night = [HealthSample(start: Date(timeIntervalSince1970: 1_797_310_000), end: Date(timeIntervalSince1970: 1_797_330_000), value: 1)]
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn(night)
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(of: [], in: interval).execute()

            #expect(actual == HealthSamples())
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    @Test func withTheHealthDataTurnedOffNoKindIsReadOrNamedUnread() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let use = MockHealthUsePreference()
                given(use).isOn.willReturn(false)
                return use
            }
            Container.medicationUsePreference.register {
                let use = MockMedicationUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let night = [HealthSample(start: Date(timeIntervalSince1970: 1_797_310_000), end: Date(timeIntervalSince1970: 1_797_330_000), value: 1)]
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn(night)
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(of: [.sleep, .heartRateVariability], in: interval).execute()

            #expect(actual == HealthSamples())
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    // The sheet holds kinds added since the person answered it, sleep among those they were asked about.
    @Test func aKindNeverAskedAboutIsNotReadAndTheOtherIs() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let use = MockHealthUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            Container.medicationUsePreference.register {
                let use = MockMedicationUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let night = [HealthSample(start: Date(timeIntervalSince1970: 1_797_310_000), end: Date(timeIntervalSince1970: 1_797_330_000), value: 1)]
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.shouldRequest)
            given(store).featureRequestStatus(of: .any).willProduce { $0 == .sleep ? .unnecessary : .shouldRequest }
            given(store).samples(of: .any, in: .any).willReturn(night)
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(of: [.sleep, .heartRateVariability], in: interval).execute()

            #expect(actual == HealthSamples([.sleep: night]))
            verify(store).samples(of: .value(.heartRateVariability), in: .any).called(.never)
        }
    }

    @Test func aKindRefusedHasNoSamplesAndTheOtherComesBack() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let use = MockHealthUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            Container.medicationUsePreference.register {
                let use = MockMedicationUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let night = [HealthSample(start: Date(timeIntervalSince1970: 1_797_310_000), end: Date(timeIntervalSince1970: 1_797_330_000), value: 1)]
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willProduce { type, _ in
                guard type == .sleep else { throw HealthServiceError.notAuthorized }
                return night
            }
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(of: [.sleep, .heartRateVariability], in: interval).execute()

            #expect(actual == HealthSamples([.sleep: night]))
        }
    }

    @Test func aKindHealthKitCannotReadIsNamedAndTheOtherComesBack() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let use = MockHealthUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            Container.medicationUsePreference.register {
                let use = MockMedicationUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let night = [HealthSample(start: Date(timeIntervalSince1970: 1_797_310_000), end: Date(timeIntervalSince1970: 1_797_330_000), value: 1)]
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willProduce { type, _ in
                guard type == .sleep else { throw HealthServiceError.cannotRead }
                return night
            }
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(of: [.sleep, .heartRateVariability], in: interval).execute()

            #expect(actual == HealthSamples([.sleep: night], unreadKinds: [.heartRateVariability]))
        }
    }

    @Test func withoutHealthDataThereAreNoSamples() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let use = MockHealthUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            Container.medicationUsePreference.register {
                let use = MockMedicationUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let night = [HealthSample(start: Date(timeIntervalSince1970: 1_797_310_000), end: Date(timeIntervalSince1970: 1_797_330_000), value: 1)]
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(false)
            given(store).samples(of: .any, in: .any).willReturn(night)
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(of: [.sleep, .heartRateVariability], in: interval).execute()

            #expect(actual == HealthSamples())
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    @Test func whetherThePersonWasAskedThatHealthKitCannotSayThrowsCannotRead() async {
        await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let use = MockHealthUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            Container.medicationUsePreference.register {
                let use = MockMedicationUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willThrow(HealthServiceError.cannotAuthorize)
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            await #expect(throws: HealthServiceError.cannotRead) {
                _ = try await sut.healthSamples(of: [.sleep], in: interval).execute()
            }

        }
    }

    @Test func aReadCancelledAfterTheFirstKindReadsNoOther() async {
        await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUsePreference.register {
                let use = MockHealthUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            Container.medicationUsePreference.register {
                let use = MockMedicationUsePreference()
                given(use).isOn.willReturn(true)
                return use
            }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willProduce { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return []
            }
            Container.healthServiceStore.register { store }

            let sut = Container.healthService()
            var actual: (any Error)?
            do {
                _ = try await sut.healthSamples(of: [.sleep, .heartRateVariability], in: interval).execute()
            } catch {
                actual = error
            }

            #expect(actual is CancellationError)
            verify(store).samples(of: .any, in: .any).called(.once)
        }
    }

    // The switch is read as the work runs, so work built while it was on reads nothing once it is off.
    @Test func aReadBuiltBeforeTheHealthDataWasTurnedOffReadsNoKind() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            let suite = "HealthServiceFewKindsTests.\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            Container.healthUseDefaults.register { defaults }
            Container.healthUsePreference.useProduction()
            Container.medicationUsePreference.register { MockMedicationUsePreference() }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([HealthSample(start: interval.start, end: interval.end, value: 1)])
            Container.healthServiceStore.register { store }

            let read = Container.healthService().healthSamples(of: [.sleep], in: interval)
            Container.healthUsePreference().turnOff()
            let actual = try await read.execute()

            #expect(actual == HealthSamples())
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }
}
