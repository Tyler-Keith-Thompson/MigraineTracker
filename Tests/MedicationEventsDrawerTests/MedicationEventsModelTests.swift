import DependencyInjection
import Foundation
import HealthService
@testable import MedicationEventsDrawer
import MigraineLog
import Mockable
import Testing

// The model's reads through a mocked Health store and clock. No test hosts a view: a read runs to
// its end with none. Main actor, as the model is.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct MedicationEventsModelTests {
    @Test func aRefreshListsEveryEventOfTheLastThreeDaysEarliestFirstWithEachMedicationLetteredInOrderOfFirstAppearance() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_379_200)
            let ibuprofen = MedicationConceptIdentifier("Ibuprofen 200 mg")
            let sumatriptan = MedicationConceptIdentifier("Sumatriptan 50 mg")
            let scheduled = Date(timeIntervalSince1970: 1_797_296_400)
            let taken = StoredMedicationDose(
                sampleIdentifier: try #require(UUID(uuidString: "1A2B3C4D-0000-4000-8000-000000000001")),
                medication: ibuprofen,
                date: Date(timeIntervalSince1970: 1_797_296_523),
                endDate: Date(timeIntervalSince1970: 1_797_296_524),
                logStatus: .taken,
                scheduleType: .schedule,
                scheduledDate: scheduled
            )
            let undone = StoredMedicationDose(
                sampleIdentifier: try #require(UUID(uuidString: "5E6F7A8B-0000-4000-8000-000000000002")),
                medication: ibuprofen,
                date: Date(timeIntervalSince1970: 1_797_296_524),
                logStatus: .notLogged,
                scheduleType: .schedule,
                scheduledDate: scheduled
            )
            let asNeeded = StoredMedicationDose(
                sampleIdentifier: try #require(UUID(uuidString: "9C0D1E2F-0000-4000-8000-000000000003")),
                medication: sumatriptan,
                date: Date(timeIntervalSince1970: 1_797_372_045),
                logStatus: .notLogged,
                scheduleType: .asNeeded
            )
            let store = MockHealthStore()
            given(store).medicationDoses(in: .any).willReturn([asNeeded, undone, taken])
            Container.healthServiceStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let expectedInterval = DateInterval(start: Date(timeIntervalSince1970: 1_797_120_000), end: now)
            let expected = MedicationEventsState.read(
                [
                    MedicationEvent(
                        sample: "1A2B3C4D",
                        medication: "Medication A",
                        logStatus: .taken,
                        start: Date(timeIntervalSince1970: 1_797_296_523),
                        end: Date(timeIntervalSince1970: 1_797_296_524),
                        scheduled: scheduled,
                        scheduleType: .schedule
                    ),
                    MedicationEvent(
                        sample: "5E6F7A8B",
                        medication: "Medication A",
                        logStatus: .notLogged,
                        start: Date(timeIntervalSince1970: 1_797_296_524),
                        end: Date(timeIntervalSince1970: 1_797_296_524),
                        scheduled: scheduled,
                        scheduleType: .schedule
                    ),
                    MedicationEvent(
                        sample: "9C0D1E2F",
                        medication: "Medication B",
                        logStatus: .notLogged,
                        start: Date(timeIntervalSince1970: 1_797_372_045),
                        end: Date(timeIntervalSince1970: 1_797_372_045),
                        scheduled: nil,
                        scheduleType: .asNeeded
                    )
                ],
                in: expectedInterval
            )

            let sut = MedicationEventsModel()
            await sut.refresh().value

            #expect(sut.state == expected)
            verify(store).medicationDoses(in: .value(expectedInterval)).called(.once)
        }
    }

    @Test func aModelReadsNothingUntilRefreshed() {
        withTestContainer {
            let store = MockHealthStore()
            Container.healthServiceStore.register { store }
            let clock = MockWallClock()
            Container.migraineLogClock.register { clock }
            let expected = MedicationEventsState.notRead

            let sut = MedicationEventsModel()

            #expect(sut.state == expected)
            verify(store).medicationDoses(in: .any).called(.never)
        }
    }

    @Test func aRefreshShowsReadingUntilItEnds() async {
        await withTestContainer {
            let store = MockHealthStore()
            given(store).medicationDoses(in: .any).willReturn([])
            Container.healthServiceStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            let expected = MedicationEventsState.reading

            let sut = MedicationEventsModel()
            let job = sut.refresh()
            let actual = sut.state
            await job.value

            #expect(actual == expected)
        }
    }

    // Both calls come before the first read can run, since neither suspends the main actor.
    @Test func aRefreshAskedForWhileOneRunsReadsNothingMore() async {
        await withTestContainer {
            let store = MockHealthStore()
            given(store).medicationDoses(in: .any).willReturn([])
            Container.healthServiceStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }

            let sut = MedicationEventsModel()
            let first = sut.refresh()
            let second = sut.refresh()
            await first.value
            await second.value

            verify(store).medicationDoses(in: .any).called(.once)
        }
    }

    @Test func aRefreshOnceTheLastEndsReadsAgainUpToTheClocksTimeThen() async throws {
        try await withTestContainer {
            let first = Date(timeIntervalSince1970: 1_797_379_200)
            let second = Date(timeIntervalSince1970: 1_797_379_200 + 60)
            let dose = StoredMedicationDose(
                sampleIdentifier: try #require(UUID(uuidString: "0A1B2C3D-0000-4000-8000-000000000004")),
                medication: MedicationConceptIdentifier("Ibuprofen 200 mg"),
                date: Date(timeIntervalSince1970: 1_797_379_200 + 30),
                logStatus: .taken,
                scheduleType: .asNeeded
            )
            let store = MockHealthStore()
            given(store).medicationDoses(in: .any).willReturn([]).medicationDoses(in: .any).willReturn([dose])
            Container.healthServiceStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(first).now.willReturn(second)
            Container.migraineLogClock.register { clock }
            let expectedInterval = DateInterval(start: second.addingTimeInterval(-259_200), end: second)
            let expected = MedicationEventsState.read(
                [
                    MedicationEvent(
                        sample: "0A1B2C3D",
                        medication: "Medication A",
                        logStatus: .taken,
                        start: Date(timeIntervalSince1970: 1_797_379_200 + 30),
                        end: Date(timeIntervalSince1970: 1_797_379_200 + 30),
                        scheduled: nil,
                        scheduleType: .asNeeded
                    )
                ],
                in: expectedInterval
            )

            let sut = MedicationEventsModel()
            await sut.refresh().value
            await sut.refresh().value

            #expect(sut.state == expected)
            verify(store).medicationDoses(in: .any).called(.exactly(2))
        }
    }

    @Test func aStoreThatCannotReadFailsTheReadNamingItsError() async {
        await withTestContainer {
            let store = MockHealthStore()
            given(store).medicationDoses(in: .any).willThrow(HealthServiceError.cannotRead)
            Container.healthServiceStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            let expected = MedicationEventsState.readFailed("cannotRead")

            let sut = MedicationEventsModel()
            await sut.refresh().value

            #expect(sut.state == expected)
        }
    }

    @Test(arguments: [(0, "A"), (1, "B"), (25, "Z"), (26, "AA"), (27, "AB"), (51, "AZ"), (52, "BA"), (701, "ZZ"), (702, "AAA")])
    func medicationsAreLetteredAsASpreadsheetNamesItsColumns(index: Int, expected: String) {
        let actual = MedicationEvent.letter(at: index)

        #expect(actual == expected)
    }

    @Test func noEventsListNoMedications() {
        let expected: [MedicationEvent] = []

        let actual = MedicationEvent.events(from: [])

        #expect(actual == expected)
    }
}
