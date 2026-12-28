// ViewInspector hosts views on watchOS through the host app's root view (tools/watchos:test_host),
// which only the watch simulator has: these run there alone (HOSTED_SIMULATOR_TESTS).
#if os(watchOS)
import Afluent
import AfluentTesting
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import SwiftUI
import Synchronization
import Testing
import ViewInspector
import WatchTransfer
@testable import WatchHomeFeature

// The question before a kind of pain logged here in the last two hours is logged again, whatever was
// logged between, from the log button and from the sheet. The services are real over a mocked watch
// session, as in WatchHomeViewTests.swift, which says more. 2026-12-15T15:00Z is 1_797_346_800.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)), .hostedViewsGone)
struct WatchHomeViewRepeatTests {
    @Test func aMigraineAfterAHeadacheAndAnotherMigraineAsksAndLogAnotherLogsIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedQuestion = "You logged a migraine at 3:00\u{202F}PM. Log another?"
                let actualQuestion = Mutex<String?>(nil)
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: WatchLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        let sheet = try view.find(WatchPainKindPicker.self)
                        let question = try sheet.find(viewWithAccessibilityIdentifier: "painKindQuestion").text().string()
                        actualQuestion.withLock { $0 = question }
                        try sheet.find(button: "Log another").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualKinds = kept.map(\.kind)

                #expect(actualQuestion.withLock { $0 } == expectedQuestion)
                #expect(actualKinds.count == 3)
                #expect(actualKinds.count { $0 == .migraine } == 2)
            }
        }
    }

    // Two presentations of one screen, one asked for while the other closes, can leave watchOS showing no
    // sheet at all until the app is opened again. Each button is tapped with the last one's sheet still
    // open, so a second presentation would show beside the first.
    @Test func theKindsTheLegendAndTheQuestionShareOneSheet() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                Container.recentEntries().update(with: .logged(MigraineEntry(start: hour.addingTimeInterval(-600))), at: hour)
                let expectedPresentations = [1, 1, 1]
                var actualPresentations: [Int] = []
                let sut = WatchHomeView()

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    for button in ["logAnotherKind", "symbolLegend", "logMigraine"] {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: button).button().tap()
                        }
                        try await sut.inspection.inspect { view in
                            actualPresentations.append(
                                view.findAll(ViewType.Sheet.self).count + view.findAll(ViewType.ConfirmationDialog.self).count
                            )
                        }
                    }
                }

                #expect(actualPresentations == expectedPresentations)
            }
        }
    }

    // Siri's entry is in the record alone, as it is once the iPhone has it and the watch's log dropped it.
    @Test func anEntrySiriLoggedIsAskedAboutBeforeTheButtonLogsAnother() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedQuestion = "You logged a migraine at 2:50\u{202F}PM. Log another?"
                var actualQuestion: String?
                let sut = WatchHomeView()

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    Container.recentEntries().update(with: .logged(MigraineEntry(start: hour.addingTimeInterval(-600))), at: hour)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualQuestion = try view.find(viewWithAccessibilityIdentifier: "painKindQuestion").text().string()
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(actualQuestion == expectedQuestion)
                #expect(kept.isEmpty)
            }
        }
    }

    @Test func cancellingTheButtonsQuestionLogsNothingMore() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedQuestion = "You logged a migraine at 3:00\u{202F}PM. Log another?"
                let actualQuestion = Mutex<String?>(nil)
                var closed: Bool?
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: WatchLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        let sheet = try view.find(WatchPainKindPicker.self)
                        let question = try sheet.find(viewWithAccessibilityIdentifier: "painKindQuestion").text().string()
                        actualQuestion.withLock { $0 = question }
                        try sheet.find(button: "Cancel").tap()
                    }
                    try await sut.inspection.inspect { view in
                        closed = (try? view.find(WatchPainKindPicker.self)) == nil
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(actualQuestion.withLock { $0 } == expectedQuestion)
                #expect(closed == true)
                #expect(kept.count == 2)
            }
        }
    }

    @Test func aHeadacheAfterAMigraineAndAnotherHeadacheAsksInTheSheetAndLogAnotherLogsIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedQuestion = "You logged a headache at 3:00\u{202F}PM. Log another?"
                var actualQuestion: String?
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let picker = try view.find(WatchPainKindPicker.self)
                        actualQuestion = try picker.find(viewWithAccessibilityIdentifier: "painKindQuestion").text().string()
                        try picker.find(button: "Log another").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualKinds = kept.map(\.kind)

                #expect(actualQuestion == expectedQuestion)
                #expect(actualKinds.count == 3)
                #expect(actualKinds.count { $0 == .headache } == 2)
            }
        }
    }

    @Test func cancellingTheSheetsQuestionLogsNothingMore() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedQuestion = "You logged a headache at 3:00\u{202F}PM. Log another?"
                var actualQuestion: String?
                var closed: Bool?
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let picker = try view.find(WatchPainKindPicker.self)
                        actualQuestion = try picker.find(viewWithAccessibilityIdentifier: "painKindQuestion").text().string()
                        try picker.find(button: "Cancel").tap()
                    }
                    try await sut.inspection.inspect { view in
                        closed = (try? view.find(WatchPainKindPicker.self)) == nil
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(actualQuestion == expectedQuestion)
                #expect(closed == true)
                #expect(kept.count == 2)
            }
        }
    }

    @Test func closingTheSheetAtItsQuestionLogsNothingMore() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                var closed: Bool?
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: "You logged a headache at 3:00\u{202F}PM. Log another?")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.Sheet.self).dismiss()
                    }
                    try await sut.inspection.inspect { view in
                        closed = (try? view.find(WatchPainKindPicker.self)) == nil
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(closed == true)
                #expect(kept.count == 2)
            }
        }
    }

    @Test func anUndoneEntryIsNotCountedAsARepeat() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedKinds = [PainKind.headache]
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "undoMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache removed") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualKinds = kept.map(\.kind)

                #expect(actualKinds == expectedKinds)
            }
        }
    }

    @Test func aDifferentJointIsNotARepeat() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedPlaces: Set = [PainKind.jointPain(.knees), .jointPain(.hands)]
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Joint pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Knees").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: "Joint pain in the knees logged at 3:00\u{202F}PM")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Joint pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Hands").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: "Joint pain in the hands logged at 3:00\u{202F}PM")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualKinds = kept.map(\.kind)

                #expect(actualKinds.count == 2)
                #expect(Set(actualKinds) == expectedPlaces)
            }
        }
    }

    @Test func exactlyTwoHoursLaterTheSheetStillAsks() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                let now = Mutex(hour)
                given(clock).now.willProduce { now.withLock { $0 } }
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedQuestion = "You logged a headache at 3:00\u{202F}PM. Log another?"
                var actualQuestion: String?
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    now.withLock { $0 = hour.addingTimeInterval(7_200) }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let picker = try view.find(WatchPainKindPicker.self)
                        actualQuestion = try picker.find(viewWithAccessibilityIdentifier: "painKindQuestion").text().string()
                        try picker.find(button: "Cancel").tap()
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(actualQuestion == expectedQuestion)
                #expect(kept.count == 1)
            }
        }
    }

    @Test func moreThanTwoHoursLaterTheSheetLogsWithoutAsking() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                let now = Mutex(hour)
                given(clock).now.willProduce { now.withLock { $0 } }
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedStarts = [hour, hour.addingTimeInterval(7_201)]
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    now.withLock { $0 = hour.addingTimeInterval(7_201) }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 5:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualStarts = kept.map(\.start)

                #expect(actualStarts == expectedStarts)
            }
        }
    }
}
#endif
