import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
@testable import MedicationEventsDrawer
import MigraineLog
import Mockable
import SwiftUI
import Testing
import ViewInspector

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The entry is for reading what HealthKit records without showing what the person takes: these pin
// that each event's letter, status, schedule type and times show, and that no medication's name or
// identifier does. Times show in UTC here, set through the environment, so the strings don't turn
// on the simulator's time zone.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct MedicationEventsViewTests {
    @Test func eachEventShowsItsLetterStatusScheduleTypeAndEveryTimeToTheSecondAndNoMedicationName() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let scheduled = Date(timeIntervalSince1970: 1_797_296_400)
                let taken = StoredMedicationDose(
                    sampleIdentifier: try #require(UUID(uuidString: "1A2B3C4D-0000-4000-8000-000000000001")),
                    medication: MedicationConceptIdentifier("Ibuprofen 200 mg"),
                    date: Date(timeIntervalSince1970: 1_797_296_523),
                    endDate: Date(timeIntervalSince1970: 1_797_296_524),
                    logStatus: .taken,
                    scheduleType: .schedule,
                    scheduledDate: scheduled
                )
                let asNeeded = StoredMedicationDose(
                    sampleIdentifier: try #require(UUID(uuidString: "9C0D1E2F-0000-4000-8000-000000000003")),
                    medication: MedicationConceptIdentifier("Sumatriptan 50 mg"),
                    date: Date(timeIntervalSince1970: 1_797_372_045),
                    logStatus: .notLogged,
                    scheduleType: .asNeeded
                )
                let store = MockHealthStore()
                given(store).medicationDoses(in: .any).willReturn([asNeeded, taken])
                Container.healthServiceStore.register { store }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
                Container.migraineLogClock.register { clock }
                let utc = try #require(TimeZone(identifier: "UTC"))
                let expectedTexts = [
                    "2 events from 2026-12-13T00:00:00Z to 2026-12-16T00:00:00Z",
                    "Event 1A2B3C4D",
                    "Medication A",
                    "taken",
                    "schedule",
                    "2026-12-15T01:02:03Z",
                    "2026-12-15T01:02:04Z",
                    "2026-12-15T01:00:00Z",
                    "Event 9C0D1E2F",
                    "Medication B",
                    "notLogged",
                    "asNeeded",
                    "2026-12-15T22:00:45Z",
                    "none"
                ]
                let names = ["Ibuprofen", "Sumatriptan"]
                var actualTexts: [String] = []

                let model = MedicationEventsModel()
                await model.refresh().value
                let sut = MedicationEventsView(model: model)
                try await ViewHosting.host(sut.environment(\.timeZone, utc)) {
                    try await sut.inspection.inspect { view in
                        actualTexts = view.findAll(ViewType.Text.self).compactMap { try? $0.string() }
                    }
                }

                for expected in expectedTexts {
                    #expect(actualTexts.contains(expected), "\(expected) not shown")
                }
                for name in names {
                    #expect(!actualTexts.contains { $0.contains(name) }, "\(name) shown")
                }
            }
        }
    }

    @Test func refreshReadsTheEventsAgainAndShowsWhatTheStoreNowHolds() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let dose = StoredMedicationDose(
                    medication: MedicationConceptIdentifier("Ibuprofen 200 mg"),
                    date: Date(timeIntervalSince1970: 1_797_296_523),
                    logStatus: .taken,
                    scheduleType: .asNeeded
                )
                let store = MockHealthStore()
                given(store).medicationDoses(in: .any).willReturn([]).medicationDoses(in: .any).willReturn([dose])
                Container.healthServiceStore.register { store }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
                Container.migraineLogClock.register { clock }
                let utc = try #require(TimeZone(identifier: "UTC"))
                let expectedBefore = "Not read yet"
                let expectedEmpty = "No dose events"
                let expectedAfter = "Medication A"
                var actualBefore: String?
                var actualEmpty: String?
                var actualAfter: String?
                var job: Task<Void, Never>?

                let model = MedicationEventsModel()
                let sut = MedicationEventsView(model: model)
                try await ViewHosting.host(sut.environment(\.timeZone, utc)) {
                    try await sut.inspection.inspect { view in
                        actualBefore = try view.find(text: expectedBefore).string()
                        try view.find(button: "Refresh").tap()
                        job = model.refresh()
                    }
                    await job?.value
                    try await sut.inspection.inspect { view in
                        actualEmpty = try view.find(text: expectedEmpty).string()
                        try view.find(button: "Refresh").tap()
                        job = model.refresh()
                    }
                    await job?.value
                    try await sut.inspection.inspect { view in
                        actualAfter = try view.find(text: expectedAfter).string()
                    }
                }

                #expect(actualBefore == expectedBefore)
                #expect(actualEmpty == expectedEmpty)
                #expect(actualAfter == expectedAfter)
                verify(store).medicationDoses(in: .any).called(.exactly(2))
            }
        }
    }

    @Test func aFailedReadSaysSoNamingTheError() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let store = MockHealthStore()
                given(store).medicationDoses(in: .any).willThrow(HealthServiceError.notAuthorized)
                Container.healthServiceStore.register { store }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
                Container.migraineLogClock.register { clock }
                let expected = "Reading failed: notAuthorized"
                var actual: String?

                let model = MedicationEventsModel()
                await model.refresh().value
                let sut = MedicationEventsView(model: model)
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    // The identifier only tells events apart, so the row shows its first 8 characters and no more.
    @Test func eachEventIsTitledByTheFirstEightHexCharactersOfItsSampleIdentifierAlone() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let dose = StoredMedicationDose(
                    sampleIdentifier: try #require(UUID(uuidString: "abcdef01-2345-4678-9abc-def012345678")),
                    medication: MedicationConceptIdentifier("Ibuprofen 200 mg"),
                    date: Date(timeIntervalSince1970: 1_797_296_523),
                    logStatus: .notLogged,
                    scheduleType: .asNeeded
                )
                let store = MockHealthStore()
                given(store).medicationDoses(in: .any).willReturn([dose])
                Container.healthServiceStore.register { store }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
                Container.migraineLogClock.register { clock }
                let expected = "Event ABCDEF01"
                let restOfIdentifier = "2345"
                var actual: String?
                var texts: [String] = []

                let model = MedicationEventsModel()
                await model.refresh().value
                let sut = MedicationEventsView(model: model)
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                        texts = view.findAll(ViewType.Text.self).compactMap { try? $0.string() }
                    }
                }

                #expect(actual == expected)
                #expect(!texts.contains { $0.contains(restOfIdentifier) })
            }
        }
    }
}
