import Afluent
import DependencyInjection
import Foundation
@testable import HealthService
import Mockable
import Testing

// The real service over a mocked Health store, with the app's own two switches: the Health data's
// and the medications', each stopping its own reads whatever the person shares in Health, and the
// headaches left alone. Where a test turns a switch, it is the real preference over a defaults suite
// of the test's own, removed when it ends.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceUseTests {
    // Read as nothing shared rather than as a failed read: no kind is named unread, so a model fitted
    // without them is kept.
    @Test func withTheHealthDataTurnedOffNoKindIsReadOrNamedUnreadAndTheDosesStillAre() async throws {
        let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
        let propranolol = MedicationConceptIdentifier("propranolol")
        try await withTestContainer {
            Container.healthService.useProduction()
            let healthOff = MockHealthUsePreference()
            given(healthOff).isOn.willReturn(false)
            Container.healthUsePreference.register { healthOff }
            let medicationsOn = MockMedicationUsePreference()
            given(medicationsOn).isOn.willReturn(true)
            Container.medicationUsePreference.register { medicationsOn }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([HealthSample(start: interval.start, end: interval.end, value: 7)])
            given(store).medications().willReturn([propranolol])
            given(store).medicationDoses(in: .any).willReturn([
                StoredMedicationDose(
                    medication: propranolol,
                    date: Date(timeIntervalSince1970: 1_797_310_000),
                    logStatus: .taken,
                    scheduleType: .asNeeded
                )
            ])
            Container.healthServiceStore.register { store }
            let expected = HealthSamples(medicationDoses: [MedicationDose(date: Date(timeIntervalSince1970: 1_797_310_000), scheduleType: .asNeeded)])
            let sut = Container.healthService()

            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            #expect(actual.unreadKinds.isEmpty)
            verify(store).featureRequestStatus().called(.never)
            verify(store).featureRequestStatus(of: .any).called(.never)
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    // Not read rather than unread: medicationDosesUnread stays false, so a model fitted without them
    // is kept.
    @Test func withTheMedicationsTurnedOffTheDosesAreNotReadAndTheKindsStillAre() async throws {
        let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
        let sample = HealthSample(start: interval.start, end: interval.end, value: 7)
        try await withTestContainer {
            Container.healthService.useProduction()
            let healthOn = MockHealthUsePreference()
            given(healthOn).isOn.willReturn(true)
            Container.healthUsePreference.register { healthOn }
            let medicationsOff = MockMedicationUsePreference()
            given(medicationsOff).isOn.willReturn(false)
            Container.medicationUsePreference.register { medicationsOff }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([sample])
            given(store).medications().willReturn([MedicationConceptIdentifier("propranolol")])
            given(store).medicationDoses(in: .any).willReturn([])
            Container.healthServiceStore.register { store }
            let expected = HealthSamples(Dictionary(uniqueKeysWithValues: HealthDataType.allCases.map { ($0, [sample]) }))
            let sut = Container.healthService()

            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            #expect(actual.medicationDoses == nil)
            #expect(!actual.medicationDosesUnread)
            verify(store).medications().called(.never)
            verify(store).medicationDoses(in: .any).called(.never)
        }
    }

    @Test func withBothTurnedOffNothingIsReadAndNothingIsNamedUnread() async throws {
        let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
        try await withTestContainer {
            Container.healthService.useProduction()
            let healthOff = MockHealthUsePreference()
            given(healthOff).isOn.willReturn(false)
            Container.healthUsePreference.register { healthOff }
            let medicationsOff = MockMedicationUsePreference()
            given(medicationsOff).isOn.willReturn(false)
            Container.medicationUsePreference.register { medicationsOff }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            Container.healthServiceStore.register { store }
            let expected = HealthSamples()
            let sut = Container.healthService()

            let actual = try await sut.healthSamples(in: interval).execute()

            #expect(actual == expected)
            #expect(actual.unreadKinds.isEmpty)
            #expect(!actual.medicationDosesUnread)
            verify(store).featureRequestStatus().called(.never)
            verify(store).samples(of: .any, in: .any).called(.never)
            verify(store).medications().called(.never)
            verify(store).medicationDoses(in: .any).called(.never)
        }
    }

    // The switch is read as the work runs: a read built before the person turned the Health data
    // off reads none of it once it runs.
    @Test func aReadBuiltBeforeTheHealthDataWasTurnedOffReadsNoKind() async throws {
        let suiteName = "HealthServiceUseTests.builtBefore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUseDefaults.register { defaults }
            Container.healthUsePreference.useProduction()
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([HealthSample(start: interval.start, end: interval.end, value: 7)])
            given(store).medications().willReturn([])
            Container.healthServiceStore.register { store }
            let sut = Container.healthService()
            let read = sut.healthSamples(in: interval)
            Container.healthUsePreference().turnOff()
            let expected = HealthSamples()

            let actual = try await read.execute()

            #expect(actual == expected)
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }

    @Test func turnedBackOnTheHealthDataAndTheMedicationsAreReadAgain() async throws {
        let suiteName = "HealthServiceUseTests.backOn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
        let sample = HealthSample(start: interval.start, end: interval.end, value: 7)
        let propranolol = MedicationConceptIdentifier("propranolol")
        try await withTestContainer {
            Container.healthService.useProduction()
            Container.healthUseDefaults.register { defaults }
            Container.healthUsePreference.useProduction()
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).featureRequestStatus().willReturn(.unnecessary)
            given(store).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(store).samples(of: .any, in: .any).willReturn([sample])
            given(store).medications().willReturn([propranolol])
            given(store).medicationDoses(in: .any).willReturn([
                StoredMedicationDose(
                    medication: propranolol,
                    date: Date(timeIntervalSince1970: 1_797_310_000),
                    logStatus: .taken,
                    scheduleType: .asNeeded
                )
            ])
            Container.healthServiceStore.register { store }
            let health = Container.healthUsePreference()
            let medications = Container.medicationUsePreference()
            let sut = Container.healthService()
            health.turnOff()
            medications.turnOff()
            let whileOff = try await sut.healthSamples(in: interval).execute()
            let expected = HealthSamples(
                Dictionary(uniqueKeysWithValues: HealthDataType.allCases.map { ($0, [sample]) }),
                medicationDoses: [MedicationDose(date: Date(timeIntervalSince1970: 1_797_310_000), scheduleType: .asNeeded)]
            )

            health.turnOn()
            medications.turnOn()

            let actual = try await sut.healthSamples(in: interval).execute()
            #expect(whileOff == HealthSamples())
            #expect(actual == expected)
            verify(store).medicationDoses(in: .any).called(.once)
        }
    }

    // The switches are for the predictions: other apps' headaches are read back as before.
    @Test func withBothTurnedOffOtherAppsHeadachesAreStillRead() async throws {
        let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
        try await withTestContainer {
            Container.healthService.useProduction()
            let healthOff = MockHealthUsePreference()
            given(healthOff).isOn.willReturn(false)
            Container.healthUsePreference.register { healthOff }
            let medicationsOff = MockMedicationUsePreference()
            given(medicationsOff).isOn.willReturn(false)
            Container.medicationUsePreference.register { medicationsOff }
            let store = MockHealthStore()
            given(store).isHealthDataAvailable.willReturn(true)
            given(store).headaches(in: .any).willReturn([
                StoredHeadache(
                    start: Date(timeIntervalSince1970: 1_797_349_320),
                    end: Date(timeIntervalSince1970: 1_797_352_920),
                    severity: .mild,
                    isFromThisApp: false
                )
            ])
            Container.healthServiceStore.register { store }
            let expected = [
                Headache(start: Date(timeIntervalSince1970: 1_797_349_320), end: Date(timeIntervalSince1970: 1_797_352_920), severity: .mild)
            ]
            let sut = Container.healthService()

            let actual = try await sut.headaches(in: interval).execute()

            #expect(actual == expected)
        }
    }
}
