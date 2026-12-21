import Afluent
import DependencyInjection
import Foundation
import HealthService
import Mockable
import Testing

// The real service over a mocked Health store: the Health data read for the predictions, only once
// the person was asked, each kind the person refused or was never asked about read as none.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceSamplesTests {
    @Test func onceRequestedEveryKindIsReadOnceOverTheIntervalAndComesBackByKind() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let steps = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 812)]
            let sleep = [HealthSample(start: Date(timeIntervalSince1970: 1_797_310_000), end: Date(timeIntervalSince1970: 1_797_330_000), value: 1)]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willProduce { type, _ in
                switch type {
                case .steps: steps
                case .sleep: sleep
                default: []
                }
            }
            Container.healthServiceStore.register { store }
            let expected = HealthSamples([.steps: steps, .sleep: sleep])

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            for type in HealthDataType.allCases {
                verify(store).samples(of: .value(type), in: .value(interval)).called(.once)
            }
        }
    }

    @Test(arguments: [HealthRequestStatus.shouldRequest, .unknown])
    func beforeThePersonIsAskedTheSamplesAreEmptyAndNoKindIsRead(status: HealthRequestStatus) async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(status)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willReturn([HealthSample(start: .distantPast, end: .distantPast, value: 1)])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples()

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    @Test func withoutHealthDataTheSamplesAreEmptyAndHealthKitIsNotConsulted() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(false)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willReturn([HealthSample(start: .distantPast, end: .distantPast, value: 1)])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples()

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            verify(store).featureRequestStatus().called(.never)
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    // HealthKit refuses a read of a kind it says the person was never asked about; a refused kind
    // reads as none. Either way the kind has no samples and the others still come back.
    @Test func aKindHealthKitRefusesForWantOfAccessHasNoSamplesAndTheOthersComeBack() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            let water = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 250)]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willProduce { type, _ in
                switch type {
                case .caffeine: throw HealthServiceError.notAuthorized
                case .water: return water
                default: return []
                }
            }
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples([.water: water])

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            #expect(actual[.caffeine].isEmpty)
        }
    }

    @Test func aKindHealthKitCannotReadThrowsCannotRead() async throws {
        struct Unknown: Error {}
        await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willProduce { type, _ in
                guard type != .restingHeartRate else { throw Unknown() }
                return []
            }
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthServiceError.cannotRead

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.healthSamples(in: interval).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    // A restriction, such as Screen Time's, that HealthKit tells only once a kind is read: no
    // Health data, as on a device without it.
    @Test func aKindTheStoreSaysIsUnavailableEmptiesEveryKind() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            let steps = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 812)]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willProduce { type, _ in
                guard type != .water else { throw HealthServiceError.unavailable }
                return steps
            }
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples()

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aStoreThatSaysHealthIsUnavailableWhenAskedWhetherThePersonWasAskedGivesNoSamples() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willThrow(HealthServiceError.unavailable)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willReturn([HealthSample(start: .distantPast, end: .distantPast, value: 1)])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples()

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    @Test func aStoreThatSaysThePersonWasNotAskedGivesNoSamplesAndReadsNoKind() async throws {
        try await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willThrow(HealthServiceError.notAuthorized)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willReturn([HealthSample(start: .distantPast, end: .distantPast, value: 1)])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples()

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    // The store's other errors name other calls' failures, so the read throws its own.
    @Test(arguments: [HealthServiceError.cannotAuthorize, .cannotSave, .cannotDelete, .cannotRead])
    func anyOtherErrorOfTheStoresWhetherThePersonWasAskedThrowsCannotRead(storeError: HealthServiceError) async throws {
        await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willThrow(storeError)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willReturn([])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthServiceError.cannotRead

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.healthSamples(in: interval).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test(arguments: [HealthServiceError.cannotAuthorize, .cannotSave, .cannotDelete, .cannotRead])
    func anyOtherErrorOfTheStoresForAKindThrowsCannotRead(storeError: HealthServiceError) async throws {
        await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willThrow(storeError)
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthServiceError.cannotRead

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.healthSamples(in: interval).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    // The store answers the first kind and doesn't check for cancellation itself, as a query that
    // finished before the task was cancelled doesn't, so the service's own check stops the rest.
    @Test func aReadCancelledBetweenKindsReadsNoMoreKindsAndThrowsCancellationError() async throws {
        await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willProduce { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return []
            }
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expectedReads = 1

            let sut = Container.healthService()
            var actual: (any Error)?
            do {
                _ = try await sut.healthSamples(in: interval).execute()
            } catch {
                actual = error
            }

            #expect(actual is CancellationError)
            verify(store).samples(of: .any, in: .any).called(.exactly(expectedReads))
        }
    }

    @Test func whetherThePersonWasAskedThatHealthKitCannotSayThrowsCannotRead() async throws {
        struct Unknown: Error {}
        await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willThrow(Unknown())
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willReturn([])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthServiceError.cannotRead

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.healthSamples(in: interval).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    @Test func aReadCancelledInHealthKitThrowsCancellationError() async throws {
        await withTestContainer {
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willThrow(CancellationError())
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))

            let sut = Container.healthService()
            var actual: (any Error)?
            do {
                _ = try await sut.healthSamples(in: interval).execute()
            } catch {
                actual = error
            }

            #expect(actual is CancellationError)
        }
    }

    @Test func samplesOfEveryKindEmptyEqualNoSamples() {
        let expected = HealthSamples()

        let actual = HealthSamples(Dictionary(uniqueKeysWithValues: HealthDataType.allCases.map { ($0, [HealthSample]()) }))

        #expect(actual == expected)
        #expect(actual.isEmpty)
    }
}
