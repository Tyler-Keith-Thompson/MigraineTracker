import Afluent
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Mockable
import Testing

// A Mac and Linux have no Health app, so there the production store keeps no Health data, and the
// service, over it, writes and reads nothing. The simulator's store is HealthKit's own, which the
// tests leave alone.
#if !os(iOS)
@Suite(.timeLimit(.minutes(1)))
struct HealthStoreTests {
    @Test func theProductionStoreKeepsNoHealthDataWhereTheTestsRun() {
        withTestContainer {
            Container.healthServiceStore.useProduction()
            let expected = false

            let sut = Container.healthServiceStore()
            let actual = sut.isHealthDataAvailable

            #expect(actual == expected)
        }
    }

    @Test func theProductionServiceWithoutHealthDataNeverAsksAndSavesNothing() async throws {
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
            Container.healthServiceStore.useProduction()
            let expectedNeedsAuthorization = false
            let expectedSave = HealthServiceError.unavailable

            let sut = Container.healthService()
            let actualNeedsAuthorization = try await sut.needsAuthorization().execute()
            var actualSave: HealthServiceError?
            do {
                try await sut.save(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))).execute()
            } catch {
                actualSave = error as? HealthServiceError
            }

            #expect(actualNeedsAuthorization == expectedNeedsAuthorization)
            #expect(actualSave == expectedSave)
        }
    }

    @Test func theProductionStoreWithoutHealthDataReportsThePersonNeverAsked() {
        withTestContainer {
            Container.healthServiceStore.useProduction()
            let expected = HealthSharingStatus.notDetermined

            let sut = Container.healthServiceStore()
            let actual = sut.headacheSharingStatus

            #expect(actual == expected)
        }
    }

    @Test func theProductionServiceWithoutHealthDataReadsNoSamplesOrMedicationsAndRefusesToAsk() async throws {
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
            Container.healthServiceStore.useProduction()
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expectedAccess = HealthFeatureAccess.unavailable
            let expectedMedicationAccess = MedicationAccess.unavailable
            let expectedSamples = HealthSamples()
            let expectedAsk = HealthServiceError.unavailable

            let sut = Container.healthService()
            let actualAccess = try await sut.featureAccess().execute()
            let actualMedicationAccess = try await sut.medicationAccess().execute()
            let actualSamples = try await sut.healthSamples(in: interval).execute()
            var actualAsk: HealthServiceError?
            do {
                try await sut.requestFeatureAuthorization().execute()
            } catch {
                actualAsk = error as? HealthServiceError
            }
            var actualMedicationAsk: HealthServiceError?
            do {
                try await sut.requestMedicationAuthorization().execute()
            } catch {
                actualMedicationAsk = error as? HealthServiceError
            }

            #expect(actualAccess == expectedAccess)
            #expect(actualMedicationAccess == expectedMedicationAccess)
            #expect(actualSamples == expectedSamples)
            #expect(actualAsk == expectedAsk)
            #expect(actualMedicationAsk == expectedAsk)
        }
    }

    @Test func everyCallOnTheProductionStoreWithoutHealthDataThrowsUnavailable() async {
        await withTestContainer {
            Container.healthServiceStore.useProduction()
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let sample = HeadacheSample(
                start: Date(timeIntervalSince1970: 1_797_349_320),
                end: Date(timeIntervalSince1970: 1_797_349_320),
                severity: .unspecified,
                syncIdentifier: "id",
                syncVersion: 1
            )
            let expected = [HealthServiceError?](repeating: .unavailable, count: 8)

            let sut = Container.healthServiceStore()
            var actual: [HealthServiceError?] = []
            do { _ = try await sut.headacheRequestStatus() } catch { actual.append(error as? HealthServiceError) }
            do { try await sut.requestHeadacheAuthorization() } catch { actual.append(error as? HealthServiceError) }
            do { try await sut.save(sample) } catch { actual.append(error as? HealthServiceError) }
            do { try await sut.deleteHeadaches(syncIdentifier: "id") } catch { actual.append(error as? HealthServiceError) }
            do { _ = try await sut.headaches(in: interval) } catch { actual.append(error as? HealthServiceError) }
            do { _ = try await sut.featureRequestStatus() } catch { actual.append(error as? HealthServiceError) }
            do { try await sut.requestFeatureAuthorization() } catch { actual.append(error as? HealthServiceError) }
            do { _ = try await sut.samples(of: .sleep, in: interval) } catch { actual.append(error as? HealthServiceError) }

            #expect(actual == expected)
        }
    }

    @Test func everyMedicationCallOnTheProductionStoreWithoutHealthDataThrowsUnavailable() async {
        await withTestContainer {
            Container.healthServiceStore.useProduction()
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_300_000), end: Date(timeIntervalSince1970: 1_797_400_000))
            let expected = [HealthServiceError?](repeating: .unavailable, count: 3)

            let sut = Container.healthServiceStore()
            var actual: [HealthServiceError?] = []
            do { try await sut.requestMedicationAuthorization() } catch { actual.append(error as? HealthServiceError) }
            do { _ = try await sut.medications() } catch { actual.append(error as? HealthServiceError) }
            do { _ = try await sut.medicationDoses(in: interval) } catch { actual.append(error as? HealthServiceError) }

            #expect(actual == expected)
        }
    }
}
#endif
