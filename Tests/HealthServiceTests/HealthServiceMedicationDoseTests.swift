import Afluent
import DependencyInjection
import Foundation
import HealthService
import Mockable
import Testing

// The real service over a mocked Health store: the doses read with the Health data for the
// predictions, only those taken of the medications the person picked.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceMedicationDoseTests {
    @Test func theDosesTakenOfTheSharedMedicationsComeBackWithWhenAndHowTheyWereLogged() async throws {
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
            let propranolol = MedicationConceptIdentifier("propranolol")
            let ibuprofen = MedicationConceptIdentifier("ibuprofen")
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([])
            given(store).medications().willReturn([propranolol, ibuprofen])
            given(store).medicationDoses(in: .any).willReturn([
                StoredMedicationDose(
                    medication: propranolol,
                    date: Date(timeIntervalSince1970: 1_797_310_000),
                    logStatus: .taken,
                    scheduleType: .schedule
                ),
                StoredMedicationDose(
                    medication: ibuprofen,
                    date: Date(timeIntervalSince1970: 1_797_320_000),
                    logStatus: .taken,
                    scheduleType: .asNeeded
                )
            ])
            Container.healthServiceStore.register { store }
            let expected = HealthSamples(medicationDoses: [
                MedicationDose(date: Date(timeIntervalSince1970: 1_797_310_000), scheduleType: .schedule),
                MedicationDose(date: Date(timeIntervalSince1970: 1_797_320_000), scheduleType: .asNeeded)
            ])

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            verify(store).medicationDoses(in: .value(interval)).called(.once)
        }
    }

    @Test func aDoseOfAMedicationThePersonDoesNotShareContributesNothing() async throws {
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
            let shared = MedicationConceptIdentifier("propranolol")
            let notShared = MedicationConceptIdentifier("sumatriptan")
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([])
            given(store).medications().willReturn([shared])
            given(store).medicationDoses(in: .any).willReturn([
                StoredMedicationDose(
                    medication: notShared,
                    date: Date(timeIntervalSince1970: 1_797_305_000),
                    logStatus: .taken,
                    scheduleType: .asNeeded
                ),
                StoredMedicationDose(medication: shared, date: Date(timeIntervalSince1970: 1_797_310_000), logStatus: .taken, scheduleType: .schedule)
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = [MedicationDose(date: Date(timeIntervalSince1970: 1_797_310_000), scheduleType: .schedule)]

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute().medicationDoses

            #expect(actual == expected)
        }
    }

    @Test func withNoMedicationSharedNoDoseIsReadAndNoneComeBack() async throws {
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
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([])
            given(store).medications().willReturn([])
            given(store).medicationDoses(in: .any).willReturn([
                StoredMedicationDose(
                    medication: MedicationConceptIdentifier("ibuprofen"),
                    date: Date(timeIntervalSince1970: 1_797_310_000),
                    logStatus: .taken,
                    scheduleType: .asNeeded
                )
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples()

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            verify(store).medicationDoses(in: .any).called(.never)
        }
    }

    @Test(arguments: [
        StoredMedicationDose.LogStatus.notInteracted, .notificationNotSent, .snoozed, .skipped, .notLogged
    ])
    func aDoseNotLoggedAsTakenDoesNotCount(status: StoredMedicationDose.LogStatus) async throws {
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
            let medication = MedicationConceptIdentifier("propranolol")
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([])
            given(store).medications().willReturn([medication])
            given(store).medicationDoses(in: .any).willReturn([
                StoredMedicationDose(
                    medication: medication,
                    date: Date(timeIntervalSince1970: 1_797_310_000),
                    logStatus: status,
                    scheduleType: .schedule
                ),
                StoredMedicationDose(
                    medication: medication,
                    date: Date(timeIntervalSince1970: 1_797_320_000),
                    logStatus: .taken,
                    scheduleType: .schedule
                )
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = [MedicationDose(date: Date(timeIntervalSince1970: 1_797_320_000), scheduleType: .schedule)]

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute().medicationDoses

            #expect(actual == expected)
        }
    }

    // The two sheets are apart: a person who shared medications but never answered the Health data
    // sheet still has their doses read, and no kind.
    @Test func theDosesAreReadThoughThePersonWasNeverAskedAboutTheOtherKinds() async throws {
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
            let medication = MedicationConceptIdentifier("topiramate")
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.shouldRequest)
            given(store).featureRequestStatus(of: .any).willReturn(.shouldRequest)
            given(store).samples(of: .any, in: .any).willReturn([HealthSample(start: .distantPast, end: .distantPast, value: 1)])
            given(store).medications().willReturn([medication])
            given(store).medicationDoses(in: .any).willReturn([
                StoredMedicationDose(
                    medication: medication,
                    date: Date(timeIntervalSince1970: 1_797_310_000),
                    logStatus: .taken,
                    scheduleType: .schedule
                )
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples(medicationDoses: [MedicationDose(date: Date(timeIntervalSince1970: 1_797_310_000), scheduleType: .schedule)])

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    @Test func medicationsHealthKitRefusesForWantOfAccessGiveNoDosesAndTheKindsStillComeBack() async throws {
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
            given(store).samples(of: .any, in: .any).willProduce { type, _ in type == .steps ? steps : [] }
            given(store).medications().willThrow(HealthServiceError.notAuthorized)
            given(store).medicationDoses(in: .any).willReturn([])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples([.steps: steps])

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            verify(store).medicationDoses(in: .any).called(.never)
        }
    }

    @Test func dosesHealthKitRefusesForWantOfAccessAreNone() async throws {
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
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([])
            given(store).medications().willReturn([MedicationConceptIdentifier("propranolol")])
            given(store).medicationDoses(in: .any).willThrow(HealthServiceError.notAuthorized)
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples()

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // A restriction HealthKit tells only once the medications are read: no Health data at all, as
    // for a kind.
    @Test func medicationsTheStoreSaysAreUnavailableEmptyEverything() async throws {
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
            given(store).samples(of: .any, in: .any).willReturn(steps)
            given(store).medications().willThrow(HealthServiceError.unavailable)
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples()

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // A failed dose read, such as HealthKit's database locked in a background refresh, leaves the
    // doses out, keeps the kinds already read, and says the doses weren't read, so a reader can tell
    // it from a person who shares none.
    @Test(arguments: [HealthServiceError.cannotAuthorize, .cannotSave, .cannotDelete, .cannotRead])
    func anyOtherErrorOfTheStoresForTheMedicationsLeavesTheDosesOutAndKeepsTheKinds(storeError: HealthServiceError) async throws {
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
            given(store).samples(of: .any, in: .any).willProduce { type, _ in type == .steps ? steps : [] }
            given(store).medications().willThrow(storeError)
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples([.steps: steps], medicationDosesUnread: true)

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            #expect(actual.medicationDoses == nil)
        }
    }

    @Test(arguments: [HealthServiceError.cannotAuthorize, .cannotSave, .cannotDelete, .cannotRead])
    func anyOtherErrorOfTheStoresForTheDosesLeavesTheDosesOutAndKeepsTheKinds(storeError: HealthServiceError) async throws {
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
            given(store).samples(of: .any, in: .any).willProduce { type, _ in type == .steps ? steps : [] }
            given(store).medications().willReturn([MedicationConceptIdentifier("propranolol")])
            given(store).medicationDoses(in: .any).willThrow(storeError)
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples([.steps: steps], medicationDosesUnread: true)

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            #expect(actual.medicationDoses == nil)
        }
    }

    @Test func dosesHealthKitCannotReadForAnUnknownReasonAreLeftOutAndTheKindsKept() async throws {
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
            let steps = [HealthSample(start: Date(timeIntervalSince1970: 1_797_303_600), end: Date(timeIntervalSince1970: 1_797_307_200), value: 812)]
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willProduce { type, _ in type == .steps ? steps : [] }
            given(store).medications().willReturn([MedicationConceptIdentifier("propranolol")])
            given(store).medicationDoses(in: .any).willThrow(Unknown())
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples([.steps: steps], medicationDosesUnread: true)

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // HealthKit may fail a query cancelled with its task with an error of its own: still the
    // cancellation, never doses left out.
    @Test func aDoseReadThatFailsOnceCancelledThrowsCancellationError() async throws {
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
            given(store).samples(of: .any, in: .any).willReturn([])
            given(store).medications().willReturn([MedicationConceptIdentifier("propranolol")])
            given(store).medicationDoses(in: .any).willProduce { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                throw HealthServiceError.cannotRead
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
        }
    }

    @Test func dosesReadOfASharedMedicationWithNoneTakenAreAnEmptyListNotMissing() async throws {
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
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([])
            given(store).medications().willReturn([MedicationConceptIdentifier("propranolol")])
            given(store).medicationDoses(in: .any).willReturn([
                StoredMedicationDose(
                    medication: MedicationConceptIdentifier("propranolol"),
                    date: Date(timeIntervalSince1970: 1_797_310_000),
                    logStatus: .skipped,
                    scheduleType: .schedule,
                    scheduledDate: Date(timeIntervalSince1970: 1_797_310_000)
                )
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected: [MedicationDose]? = []

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute().medicationDoses

            #expect(actual == expected)
        }
    }

    // If HealthKit logs an undo as a later event of the same reminder, the earlier one taken
    // doesn't count; one taken again after the undo does.
    @Test func ofTheEventsForOneReminderOnlyTheLatestCounts() async throws {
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
            let propranolol = MedicationConceptIdentifier("propranolol")
            let topiramate = MedicationConceptIdentifier("topiramate")
            let morning = Date(timeIntervalSince1970: 1_797_310_000)
            let noon = Date(timeIntervalSince1970: 1_797_330_000)
            let evening = Date(timeIntervalSince1970: 1_797_350_000)
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([])
            given(store).medications().willReturn([propranolol, topiramate])
            // In no order, as Health gives them. The morning's propranolol: taken, then undone. The
            // evening's: taken, undone, taken again. The noon's: taken, another reminder of the same
            // medication, and stands. The morning's topiramate, another medication at the same time:
            // taken, and stands.
            given(store).medicationDoses(in: .any).willReturn([
                StoredMedicationDose(
                    medication: propranolol,
                    date: morning.addingTimeInterval(600),
                    logStatus: .notLogged,
                    scheduleType: .schedule,
                    scheduledDate: morning
                ),
                StoredMedicationDose(medication: propranolol, date: morning, logStatus: .taken, scheduleType: .schedule, scheduledDate: morning),
                StoredMedicationDose(medication: topiramate, date: morning, logStatus: .taken, scheduleType: .schedule, scheduledDate: morning),
                StoredMedicationDose(medication: propranolol, date: noon, logStatus: .taken, scheduleType: .schedule, scheduledDate: noon),
                StoredMedicationDose(
                    medication: propranolol,
                    date: evening.addingTimeInterval(1_200),
                    logStatus: .taken,
                    scheduleType: .schedule,
                    scheduledDate: evening
                ),
                StoredMedicationDose(medication: propranolol, date: evening, logStatus: .taken, scheduleType: .schedule, scheduledDate: evening),
                StoredMedicationDose(
                    medication: propranolol,
                    date: evening.addingTimeInterval(600),
                    logStatus: .notLogged,
                    scheduleType: .schedule,
                    scheduledDate: evening
                )
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected: [MedicationDose]? = [
                MedicationDose(date: morning, scheduleType: .schedule),
                MedicationDose(date: noon, scheduleType: .schedule),
                MedicationDose(date: evening.addingTimeInterval(1_200), scheduleType: .schedule)
            ]

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute().medicationDoses

            #expect(actual == expected)
        }
    }

    // Logged at the same moment, an event not taken stands over one taken; doses taken as needed
    // have no reminder to tie them, so each counts.
    @Test func aTieForOneReminderGoesToTheEventNotTakenAndDosesAsNeededEachCount() async throws {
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
            let propranolol = MedicationConceptIdentifier("propranolol")
            let ibuprofen = MedicationConceptIdentifier("ibuprofen")
            let morning = Date(timeIntervalSince1970: 1_797_310_000)
            let noon = Date(timeIntervalSince1970: 1_797_330_000)
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([])
            given(store).medications().willReturn([propranolol, ibuprofen])
            given(store).medicationDoses(in: .any).willReturn([
                StoredMedicationDose(medication: propranolol, date: morning, logStatus: .taken, scheduleType: .schedule, scheduledDate: morning),
                StoredMedicationDose(medication: propranolol, date: morning, logStatus: .skipped, scheduleType: .schedule, scheduledDate: morning),
                StoredMedicationDose(medication: ibuprofen, date: noon, logStatus: .taken, scheduleType: .asNeeded),
                StoredMedicationDose(medication: ibuprofen, date: noon.addingTimeInterval(60), logStatus: .notLogged, scheduleType: .asNeeded),
                StoredMedicationDose(medication: ibuprofen, date: noon.addingTimeInterval(3_600), logStatus: .taken, scheduleType: .asNeeded)
            ])
            Container.healthServiceStore.register { store }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected: [MedicationDose]? = [
                MedicationDose(date: noon, scheduleType: .asNeeded),
                MedicationDose(date: noon.addingTimeInterval(3_600), scheduleType: .asNeeded)
            ]

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute().medicationDoses

            #expect(actual == expected)
        }
    }

    @Test func aDoseReadCancelledInHealthKitThrowsCancellationError() async throws {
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
            given(store).samples(of: .any, in: .any).willReturn([])
            given(store).medications().willReturn([MedicationConceptIdentifier("propranolol")])
            given(store).medicationDoses(in: .any).willThrow(CancellationError())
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

    // The store answers the last kind and doesn't check for cancellation itself, so the service's
    // own check before the medications stops them.
    @Test func aReadCancelledAfterTheKindsReadsNoMedicationsAndThrowsCancellationError() async throws {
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
            let lastKind = HealthDataType.allCases.last
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willProduce { type, _ in
                if type == lastKind {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
                return []
            }
            given(store).medications().willReturn([MedicationConceptIdentifier("propranolol")])
            given(store).medicationDoses(in: .any).willReturn([])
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
            verify(store).samples(of: .any, in: .any).called(.exactly(HealthDataType.allCases.count))
            verify(store).medications().called(.never)
        }
    }

    @Test func aReadCancelledAfterTheMedicationsReadsNoDosesAndThrowsCancellationError() async throws {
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
            given(store).featureRequestStatus().willReturn(.shouldRequest)
            given(store).featureRequestStatus(of: .any).willReturn(.shouldRequest)
            given(store).medications().willProduce {
                withUnsafeCurrentTask { $0?.cancel() }
                return [MedicationConceptIdentifier("propranolol")]
            }
            given(store).medicationDoses(in: .any).willReturn([])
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
            verify(store).medicationDoses(in: .any).called(.never)
        }
    }

    @Test func withoutHealthDataNoMedicationIsRead() async throws {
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
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = HealthSamples()

            let sut = Container.healthService()
            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            verify(store).medications().called(.never)
        }
    }

    @Test func samplesHoldingOnlyADoseAreNotEmpty() {
        let expected = false

        let doses = [MedicationDose(date: Date(timeIntervalSince1970: 1_797_310_000), scheduleType: .asNeeded)]
        let actual = HealthSamples(medicationDoses: doses).isEmpty

        #expect(actual == expected)
    }

    @Test func identifiersWrappingEqualValuesAreEqualAndOthersAreNot() {
        let propranolol = MedicationConceptIdentifier("propranolol")
        let samePropranolol = MedicationConceptIdentifier("propranolol")
        let ibuprofen = MedicationConceptIdentifier("ibuprofen")
        let aNumber = MedicationConceptIdentifier(1)
        let aNumberAsText = MedicationConceptIdentifier("1")

        let actual = [propranolol == samePropranolol, propranolol == ibuprofen, aNumber == aNumberAsText]

        #expect(actual == [true, false, false])
        #expect(Set([propranolol, samePropranolol, ibuprofen]).count == 2)
    }
}
