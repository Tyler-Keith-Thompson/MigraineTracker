import Afluent
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Mockable
import Testing

// The real service over a mocked Health store, which gives back every source's headaches, this
// app's included, as HealthKit does.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceHeadachesTests {
    @Test func headachesFromOtherSourcesComeBackAndTheAppsOwnAreLeftOut() async throws {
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
            given(store).headaches(in: .any).willReturn([
                StoredHeadache(
                    start: Date(timeIntervalSince1970: 1_797_262_920),
                    end: Date(timeIntervalSince1970: 1_797_270_120),
                    severity: .severe,
                    isFromThisApp: false
                ),
                StoredHeadache(
                    start: Date(timeIntervalSince1970: 1_797_349_320),
                    end: Date(timeIntervalSince1970: 1_797_349_320),
                    severity: .unspecified,
                    isFromThisApp: true
                ),
                StoredHeadache(
                    start: Date(timeIntervalSince1970: 1_797_352_920),
                    end: Date(timeIntervalSince1970: 1_797_356_520),
                    severity: .mild,
                    isFromThisApp: false
                )
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_200_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = [
                Headache(start: Date(timeIntervalSince1970: 1_797_262_920), end: Date(timeIntervalSince1970: 1_797_270_120), severity: .severe),
                Headache(start: Date(timeIntervalSince1970: 1_797_352_920), end: Date(timeIntervalSince1970: 1_797_356_520), severity: .mild)
            ]

            let sut = Container.healthService()
            let actual = try await sut.headaches(in: interval).execute()

            #expect(actual == expected)
            verify(store).headaches(in: .any).called(.once)
        }
    }

    @Test(arguments: [
        (HeadacheSeverity.unspecified, MigraineEntry.Severity?.none),
        (.mild, .mild),
        (.moderate, .moderate),
        (.severe, .severe)
    ])
    func eachSeverityInHealthComesBackAsTheLogsOwn(severity: HeadacheSeverity, expected: MigraineEntry.Severity?) async throws {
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
            given(store).headaches(in: .any).willReturn([
                StoredHeadache(
                    start: Date(timeIntervalSince1970: 1_797_349_320),
                    end: Date(timeIntervalSince1970: 1_797_352_920),
                    severity: severity,
                    isFromThisApp: false
                )
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))

            let sut = Container.healthService()
            let actual = try await sut.headaches(in: interval).execute().map(\.severity)

            #expect(actual == [expected])
        }
    }

    @Test func aRecordOfNoHeadacheIsLeftOut() async throws {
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
            given(store).headaches(in: .any).willReturn([
                StoredHeadache(
                    start: Date(timeIntervalSince1970: 1_797_349_320),
                    end: Date(timeIntervalSince1970: 1_797_352_920),
                    severity: .notPresent,
                    isFromThisApp: false
                )
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected: [Headache] = []

            let sut = Container.healthService()
            let actual = try await sut.headaches(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func headachesComeBackEarliestFirstWhateverOrderHealthGivesThem() async throws {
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
            given(store).headaches(in: .any).willReturn([
                StoredHeadache(
                    start: Date(timeIntervalSince1970: 1_797_352_920),
                    end: Date(timeIntervalSince1970: 1_797_356_520),
                    severity: .mild,
                    isFromThisApp: false
                ),
                StoredHeadache(
                    start: Date(timeIntervalSince1970: 1_797_262_920),
                    end: Date(timeIntervalSince1970: 1_797_270_120),
                    severity: .severe,
                    isFromThisApp: false
                )
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_200_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = [Date(timeIntervalSince1970: 1_797_262_920), Date(timeIntervalSince1970: 1_797_352_920)]

            let sut = Container.healthService()
            let actual = try await sut.headaches(in: interval).execute().map(\.start)

            #expect(actual == expected)
        }
    }

    @Test func aHeadacheThatStartedAtEitherEndOfTheIntervalIsInsideItAndOneJustOutsideIsNot() async throws {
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
            let starts: [TimeInterval] = [1_797_299_999, 1_797_300_000, 1_797_400_000, 1_797_400_001]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headaches(in: .any).willReturn(starts.map { start in
                StoredHeadache(
                    start: Date(timeIntervalSince1970: start),
                    end: Date(timeIntervalSince1970: start + 3_600),
                    severity: .moderate,
                    isFromThisApp: false
                )
            })
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = [Date(timeIntervalSince1970: 1_797_300_000), Date(timeIntervalSince1970: 1_797_400_000)]

            let sut = Container.healthService()
            let actual = try await sut.headaches(in: interval).execute().map(\.start)

            #expect(actual == expected)
        }
    }

    // The store's read, like HealthKit's predicate, leaves out a headache that started at the end of
    // the span it is given; the service asks for a second more and drops what started in it.
    @Test func theStoreIsAskedForASecondPastTheEndAndWhatStartedInThatSecondIsLeftOut() async throws {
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
            let starts: [TimeInterval] = [1_797_400_000, 1_797_400_000.5]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headaches(in: .any).willReturn(starts.map { start in
                StoredHeadache(
                    start: Date(timeIntervalSince1970: start),
                    end: Date(timeIntervalSince1970: start + 3_600),
                    severity: .moderate,
                    isFromThisApp: false
                )
            })
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expectedRead = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_001))
            let expected = [Date(timeIntervalSince1970: 1_797_400_000)]

            let sut = Container.healthService()
            let actual = try await sut.headaches(in: interval).execute().map(\.start)

            #expect(actual == expected)
            verify(store).headaches(in: .value(expectedRead)).called(.once)
        }
    }

    // HealthKit never says the person refused to let the app read: it gives back only what the app
    // wrote itself, which the service leaves out.
    @Test func aPersonWhoLetTheAppWriteButNotReadGetsNoHeadaches() async throws {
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
            given(store).headaches(in: .any).willReturn([
                StoredHeadache(
                    start: Date(timeIntervalSince1970: 1_797_349_320),
                    end: Date(timeIntervalSince1970: 1_797_349_320),
                    severity: .unspecified,
                    isFromThisApp: true
                )
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected: [Headache] = []

            let sut = Container.healthService()
            let actual = try await sut.headaches(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aPersonNotYetAskedGetsNoHeadaches() async throws {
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
            given(store).headaches(in: .any).willThrow(HealthServiceError.notAuthorized)
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected: [Headache] = []

            let sut = Container.healthService()
            let actual = try await sut.headaches(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func withoutHealthDataReadingThrowsUnavailableWithoutAskingHealthKit() async throws {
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
            given(store).headaches(in: .any).willReturn([])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthServiceError.unavailable

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.headaches(in: interval).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
            verify(store).headaches(in: .any).called(.never)
        }
    }

    @Test(arguments: [HealthServiceError.unavailable, .cannotRead])
    func aReadHealthKitRefusesThrowsWhatItSaid(failure: HealthServiceError) async throws {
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
            given(store).headaches(in: .any).willThrow(failure)
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = failure

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.headaches(in: interval).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }

    @Test func aReadThatFailsWithAnUnknownErrorThrowsCannotRead() async throws {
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
            given(store).headaches(in: .any).willThrow(Unknown())
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthServiceError.cannotRead

            let sut = Container.healthService()
            var actual: HealthServiceError?
            do {
                _ = try await sut.headaches(in: interval).execute()
            } catch {
                actual = error as? HealthServiceError
            }

            #expect(actual == expected)
        }
    }
}
