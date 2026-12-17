import Afluent
import ConcurrencyExtras
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import PressureHistory
@testable import SampleDataDrawer
import SwiftUI
import Testing
import ViewInspector

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// Seeding and clearing both write to the person's real history on a debug build, so each asks
// first: these pin that the first tap only asks, that Cancel writes nothing, and that the second
// button starts the job. The job started by a tap is read back through `seed()` or `clear()`, which
// hand back the job under way rather than start another.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SampleDataViewTests {
    @Test func seedingAsksFirstWarningItAddsToTheRealHistoryAndCancelAddsNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let history = MockPressureHistoryStore()
                let log = MockMigraineLogStore()
                Container.pressureHistoryStore.register { history }
                Container.migraineLogStore.register { log }
                let clock = MockWallClock()
                Container.migraineLogClock.register { clock }
                let expectedWarning = "Add a week of sample pressure and three sample migraines to the real history and migraine log on this "
                    + "device? Only Clear removes them."
                let expectedStatus = SampleDataStatus.idle
                var actualWarning: String?
                var seedOfferedAgain = false

                let model = SampleDataModel()
                let sut = SampleDataView(model: model)
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Seed a Week…").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualWarning = try view.find(text: expectedWarning).string()
                        try view.find(button: "Cancel").tap()
                    }
                    try await sut.inspection.inspect { view in
                        seedOfferedAgain = (try? view.find(button: "Seed a Week…")) != nil
                    }
                }

                #expect(actualWarning == expectedWarning)
                #expect(seedOfferedAgain)
                #expect(model.status == expectedStatus)
                verify(history).append(.any).called(.never)
                verify(log).append(.any).called(.never)
            }
        }
    }

    @Test func addSampleWeekAfterTheWarningSeedsTheHistoryAndTheLog() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                Container.pressureHistoryStore.useProduction()
                Container.migraineLogStore.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
                Container.migraineLogClock.register { clock }
                let everything = DateInterval(start: .distantPast, end: .distantFuture)
                let expectedStatusWhileRunning = SampleDataStatus.seeding
                let expectedMigraines = 3
                let expectedReadings = 348
                var actualStatusWhileRunning: SampleDataStatus?
                var job: Task<Void, Never>?

                let model = SampleDataModel()
                let sut = SampleDataView(model: model)
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Seed a Week…").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Add Sample Week").tap()
                        actualStatusWhileRunning = model.status
                        job = model.seed()
                    }
                }
                await job?.value
                let actualMigraines = try await Container.migraineLogStore().entries(in: everything).execute().count
                let actualReadings = try await Container.pressureHistoryStore().readings(in: everything).execute().count

                #expect(actualStatusWhileRunning == expectedStatusWhileRunning)
                #expect(actualMigraines == expectedMigraines)
                #expect(actualReadings == expectedReadings)
            }
        }
    }

    @Test func clearingAsksFirstAndCancelRemovesNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let history = MockPressureHistoryStore()
                let log = MockMigraineLogStore()
                Container.pressureHistoryStore.register { history }
                Container.migraineLogStore.register { log }
                let clock = MockWallClock()
                Container.migraineLogClock.register { clock }
                let expectedQuestion = "Delete every pressure reading and every migraine on this device? This can't be undone."
                var actualQuestion: String?
                var clearOfferedAgain = false

                let model = SampleDataModel()
                let sut = SampleDataView(model: model)
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Clear History and Migraines…").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualQuestion = try view.find(text: expectedQuestion).string()
                        try view.find(button: "Cancel").tap()
                    }
                    try await sut.inspection.inspect { view in
                        clearOfferedAgain = (try? view.find(button: "Clear History and Migraines…")) != nil
                    }
                }

                #expect(actualQuestion == expectedQuestion)
                #expect(clearOfferedAgain)
                verify(history).removeAll().called(.never)
                verify(log).removeAll().called(.never)
            }
        }
    }

    @Test func deleteAllAfterTheQuestionClearsTheHistoryAndTheLog() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                Container.pressureHistoryStore.useProduction()
                Container.migraineLogStore.useProduction()
                let clock = MockWallClock()
                Container.migraineLogClock.register { clock }
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_379_200))
                let everything = DateInterval(start: .distantPast, end: .distantFuture)
                let expectedMigraines: [MigraineEntry] = []
                let expectedStatus = SampleDataStatus.cleared
                var job: Task<Void, Never>?
                try await Container.migraineLogStore().append(entry).execute()

                let model = SampleDataModel()
                let sut = SampleDataView(model: model)
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Clear History and Migraines…").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Delete All").tap()
                        job = model.clear()
                    }
                }
                await job?.value
                let actualMigraines = try await Container.migraineLogStore().entries(in: everything).execute()

                #expect(actualMigraines == expectedMigraines)
                #expect(model.status == expectedStatus)
            }
        }
    }
}
