import Afluent
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Mockable
import Testing

// The real service over a mocked Health store: migraines and headaches are Health's, as headaches;
// every other kind of pain is never written there nor removed from there.
@Suite(.timeLimit(.minutes(1)))
struct HealthServiceKindTests {
    @Test func aHeadacheIsSavedAsAHeadacheLikeAMigraine() async throws {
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
            given(store).save(.any).willReturn()
            Container.healthServiceStore.register { store }
            let id = try #require(UUID(uuidString: "9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11"))
            let entry = MigraineEntry(id: id, start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
            let expected = HeadacheSample(
                start: Date(timeIntervalSince1970: 1_797_349_320),
                end: Date(timeIntervalSince1970: 1_797_349_320),
                severity: .unspecified,
                syncIdentifier: "9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11",
                syncVersion: 1
            )

            let sut = Container.healthService()
            try await sut.save(entry).execute()

            verify(store).save(.value(expected)).called(.once)
        }
    }

    // Authorized and available, so only the kind keeps the save away.
    @Test(arguments: [PainKind.jointPain(nil), .jointPain(.knees), .backPain, .other(name: try PainName("Sinus pain"))] as [PainKind])
    func anEntryOfAnotherKindIsNeverSavedToHealth(kind: PainKind) async throws {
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
            given(store).save(.any).willReturn()
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: kind)

            let sut = Container.healthService()
            try await sut.save(entry).execute()

            verify(store).save(.any).called(.never)
        }
    }

    // Without Health data or access a migraine's save throws; joint pain's asks nothing, so it can't.
    @Test func savingAnotherKindThrowsNothingWithoutHealthData() async throws {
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
            given(store).headacheSharingStatus.willReturn(.denied)
            Container.healthServiceStore.register { store }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)

            let sut = Container.healthService()
            try await sut.save(entry).execute()

            verify(store).save(.any).called(.never)
        }
    }

    @Test func aHeadacheIsDeletedByItsIdentifierLikeAMigraine() async throws {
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
            let entry = MigraineEntry(id: id, start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
            let expected = "9B2F6C1E-5D44-4C1A-9E0B-3F7D2A8C6E11"

            let sut = Container.healthService()
            try await sut.delete(entry).execute()

            verify(store).deleteHeadaches(syncIdentifier: .value(expected)).called(.once)
        }
    }

    @Test(arguments: [PainKind.jointPain(.hands), .backPain, .other(name: try PainName("Jaw"))] as [PainKind])
    func anEntryOfAnotherKindIsNeverDeletedFromHealth(kind: PainKind) async throws {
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
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: kind)

            let sut = Container.healthService()
            try await sut.delete(entry).execute()

            verify(store).deleteHeadaches(syncIdentifier: .any).called(.never)
        }
    }
}
