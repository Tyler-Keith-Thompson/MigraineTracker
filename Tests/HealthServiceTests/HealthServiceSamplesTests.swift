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
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let steps = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 812)]
            let sleep = [HealthSample(start: Date(timeIntervalSince1970: 1_797_310_000), end: Date(timeIntervalSince1970: 1_797_330_000), value: 1)]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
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
            given(store).featureRequestStatus(of: .any).willReturn(status)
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
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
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
            let water = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 250)]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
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

    // One kind HealthKit can't read (its database locked during a background refresh) says nothing
    // of the others: it is left out and named, and the rest come back.
    @Test func aKindHealthKitCannotReadIsLeftOutAndNamedAndTheOthersComeBack() async throws {
        struct Unknown: Error {}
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
            let water = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 250)]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willProduce { type, _ in
                switch type {
                case .restingHeartRate: throw Unknown()
                case .water: return water
                default: return []
                }
            }
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples([.water: water], unreadKinds: [.restingHeartRate])

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            for type in HealthDataType.allCases {
                verify(store).samples(of: .value(type), in: .value(interval)).called(.once)
            }
        }
    }

    // A restriction, such as Screen Time's, that HealthKit tells only once a kind is read: no
    // Health data, as on a device without it.
    @Test func aKindTheStoreSaysIsUnavailableEmptiesEveryKind() async throws {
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
            let steps = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 812)]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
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
            given(store).featureRequestStatus(of: .any).willThrow(HealthServiceError.unavailable)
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
            given(store).featureRequestStatus(of: .any).willThrow(HealthServiceError.notAuthorized)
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
            given(store).featureRequestStatus(of: .any).willThrow(storeError)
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
    func anyOtherErrorOfTheStoresForAKindLeavesItOutAndNamesIt(storeError: HealthServiceError) async throws {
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
            let steps = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 812)]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willProduce { type, _ in
                guard type != .bloodGlucose else { throw storeError }
                return type == .steps ? steps : []
            }
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples([.steps: steps], unreadKinds: [.bloodGlucose])

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // A kind added to the sheet since the person answered it makes the whole sheet's status say
    // they should be asked again; the kinds they were asked about are still read, and the new ones
    // aren't until they are.
    @Test func beforeEveryKindWasAskedAboutTheKindsAskedAboutAreReadAndTheOthersAreNot() async throws {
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
            let steps = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 812)]
            let glucose = [
                HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 95)
            ]
            let asked: Set<HealthDataType> = [.steps, .sleep]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.shouldRequest)
            given(store).featureRequestStatus(of: .any).willProduce { type in asked.contains(type) ? .unnecessary : .shouldRequest }
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willProduce { type, _ in
                switch type {
                case .steps: steps
                case .bloodGlucose: glucose
                default: []
                }
            }
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples([.steps: steps])

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            for type in HealthDataType.allCases {
                verify(store).featureRequestStatus(of: .value(type)).called(.once)
                verify(store).samples(of: .value(type), in: .any).called(asked.contains(type) ? .once : .never)
            }
        }
    }

    // Once the sheet is answered its kinds are read without asking about each.
    @Test func onceTheSheetIsAnsweredNoKindIsAskedAboutAndEveryKindIsRead() async throws {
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
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.shouldRequest)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willReturn([])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))

            let sut = Container.healthService()
            _ = try await sut.healthSamples(in: interval).execute()

            verify(store).featureRequestStatus(of: .any).called(.never)
            verify(store).samples(of: .any, in: .any).called(.exactly(HealthDataType.allCases.count))
        }
    }

    // A kind whose status HealthKit can't give counts as not asked about: left out and not named
    // unread, as one HealthKit says the person wasn't asked about is, so a status that always fails
    // doesn't mark every read as partial.
    @Test func aKindWhoseStatusHealthKitCannotSayIsLeftOutUnnamedAsOneNotAskedAboutIs() async throws {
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
            let water = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 250)]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.shouldRequest)
            given(store).featureRequestStatus(of: .any).willProduce { type in
                switch type {
                case .steps: throw HealthServiceError.cannotAuthorize
                case .caffeine: throw HealthServiceError.notAuthorized
                default: return .unnecessary
                }
            }
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willProduce { type, _ in type == .water ? water : [] }
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples([.water: water])

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            verify(store).samples(of: .value(.steps), in: .any).called(.never)
            verify(store).samples(of: .value(.caffeine), in: .any).called(.never)
        }
    }

    // A restriction HealthKit tells only once a kind's status is asked: no Health data, as when a
    // kind's read says so.
    @Test func aKindsStatusTheStoreSaysIsUnavailableEmptiesEveryKind() async throws {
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
            given(store).featureRequestStatus().willReturn(.shouldRequest)
            given(store).featureRequestStatus(of: .any).willProduce { type in
                guard type != .water else { throw HealthServiceError.unavailable }
                return .unnecessary
            }
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willReturn([HealthSample(start: .distantPast, end: .distantPast, value: 1)])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples()

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // HealthKit may fail a query cancelled with its task with an error of its own: once cancelled,
    // that is the cancellation, not a kind left out.
    @Test func aKindThatFailsOnceTheReadIsCancelledThrowsCancellationError() async throws {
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
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).medications().willReturn([])
            given(store).samples(of: .any, in: .any).willProduce { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
                throw Unknown()
            }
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
            verify(store).samples(of: .any, in: .any).called(.once)
        }
    }

    // The store answers the first kind and doesn't check for cancellation itself, as a query that
    // finished before the task was cancelled doesn't, so the service's own check stops the rest.
    @Test func aReadCancelledBetweenKindsReadsNoMoreKindsAndThrowsCancellationError() async throws {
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
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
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
            given(store).featureRequestStatus(of: .any).willThrow(Unknown())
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
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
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

    @Test func samplesWithAKindUnreadDifferFromNoSamplesThoughBothAreEmpty() {
        let unread = HealthSamples(unreadKinds: [.steps])

        let actual = HealthSamples()

        #expect(actual != unread)
        #expect(unread.isEmpty)
    }

    @Test func samplesOfEveryKindEmptyEqualNoSamples() {
        let expected = HealthSamples()

        let actual = HealthSamples(Dictionary(uniqueKeysWithValues: HealthDataType.allCases.map { ($0, [HealthSample]()) }))

        #expect(actual == expected)
        #expect(actual.isEmpty)
    }
}
