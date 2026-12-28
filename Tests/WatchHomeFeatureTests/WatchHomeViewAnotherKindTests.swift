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
import Testing
import ViewInspector
import WatchTransfer
@testable import WatchHomeFeature

// How the watch answers a kind of pain picked under "Log another kind of pain": the words, Undo, what
// VoiceOver says and a save that fails. The services are real over a mocked watch session, as in
// WatchHomeViewTests.swift, which says more. 2026-12-15T15:00Z is 1_797_346_800.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)), .hostedViewsGone)
struct WatchHomeViewAnotherKindTests {
    @Test func anotherKindLoggedSaysWhatAndWhenAndOffersUndo() async throws {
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let expectedWords = "Headache logged at 3:00\u{202F}PM"
                var actualLabel: String?
                var actualUndo: String?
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
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "logMigraine").accessibilityLabel().string()
                        actualUndo = try view.find(viewWithAccessibilityIdentifier: "undoMigraine").accessibilityLabel().string()
                    }
                }
                #expect(actualLabel == expectedWords)
                #expect(actualUndo == "Undo the headache just logged")
                verify(announcements).announce(.value(expectedWords)).called(.once)
                verify(announcements).announce(.any).called(.once)
            }
        }
    }

    @Test func anotherKindSavedFeelsLikeSuccess() {
        let sut = WatchLogState.logged(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_346_800), kind: .headache))

        let actual = sut.feedback

        #expect(actual == .success)
    }

    @Test func undoRemovesAnotherKind() async throws {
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
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "undoMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache removed") }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(kept.isEmpty)
                verify(session).transferUserInfo(.any).called(.never)
            }
        }
    }

    @Test func anotherKindNotSavedSaysWhereToTryAgain() async throws {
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
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let expectedWords = "Your headache wasn't saved. Tap \"Log another kind of pain\" to try again."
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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                verify(announcements).announce(.value(expectedWords)).called(.once)
                verify(announcements).announce(.any).called(.once)
            }
        }
    }

    @Test func theMainKindPickedInTheSheetAndNotSavedPointsToItsButton() async throws {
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
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let expectedWords = "Your migraine wasn't saved. Tap the button to try again."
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
                        try view.find(button: "Migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                verify(announcements).announce(.value(expectedWords)).called(.once)
            }
        }
    }

    @Test func theMainKindStillTakesOneTapAfterAnotherKind() async throws {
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
                let expectedKinds = [PainKind.headache, .migraine]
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
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: WatchLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:00\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualKinds = kept.map(\.kind)

                #expect(actualKinds == expectedKinds)
            }
        }
    }
}
#endif
