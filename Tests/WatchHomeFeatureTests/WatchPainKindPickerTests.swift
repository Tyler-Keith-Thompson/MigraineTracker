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

// The sheet behind "Log another kind of pain", opened from the watch's screen with its services real over
// a mocked watch session, as WatchHomeViewTests runs it: what each step asks and what a pick logs.
// 2026-12-15T15:00Z is 1_797_346_800.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)), .hostedViewsGone)
struct WatchPainKindPickerTests {
    @Test func theButtonOpensTheKindsAndLogsNothing() async throws {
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
                let expectedButtons = ["Migraine", "Headache", "Joint pain", "Back pain", "Other", "Cancel"]
                var actualLabel: String?
                var openedBeforeTheTap: Bool?
                var actualQuestion: String?
                var actualButtons: [String]?
                let sut = WatchHomeView()

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        let button = try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button()
                        actualLabel = try button.accessibilityLabel().string()
                        openedBeforeTheTap = (try? view.find(WatchPainKindPicker.self)) != nil
                        try button.tap()
                    }
                    try await sut.inspection.inspect { view in
                        let picker = try view.find(WatchPainKindPicker.self)
                        actualQuestion = try picker.find(viewWithAccessibilityIdentifier: "painKindQuestion").text().string()
                        actualButtons = try picker.findAll(ViewType.Button.self).map { try $0.accessibilityLabel().string() }
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(actualLabel == "Log another kind of pain")
                #expect(openedBeforeTheTap == false)
                #expect(actualQuestion == "What kind of pain?")
                #expect(actualButtons == expectedButtons)
                #expect(kept.isEmpty)
            }
        }
    }

    @Test(arguments: [
        (["Migraine"], PainKind.migraine),
        (["Headache"], .headache),
        (["Back pain"], .backPain),
        (["Joint pain", "Hands"], .jointPain(.hands)),
        (["Joint pain", "Knees"], .jointPain(.knees)),
        (["Joint pain", "Hips"], .jointPain(.hips)),
        (["Joint pain", "Back"], .jointPain(.back)),
        (["Joint pain", "Somewhere else"], .jointPain(.other)),
        (["Joint pain", "Don't say where"], .jointPain(nil))
    ])
    func theKindPickedIsLogged(taps: [String], expected: PainKind) async throws {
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
                let expectedKinds = [expected]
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
                    for title in taps {
                        try await sut.inspection.inspect { view in
                            try view.find(WatchPainKindPicker.self).find(button: title).tap()
                        }
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        closed = (try? view.find(WatchPainKindPicker.self)) == nil
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualKinds = kept.map(\.kind)

                #expect(actualKinds == expectedKinds)
                #expect(closed == true)
            }
        }
    }

    @Test func aNamedKindIsLoggedUnderItsName() async throws {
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
                let expectedKinds = [PainKind.other(name: try PainName("Sinus pain"))]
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
                        try view.find(button: "Other").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "painName").textField().setInput(" Sinus pain ")
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Log it").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualKinds = kept.map(\.kind)

                #expect(actualKinds == expectedKinds)
            }
        }
    }

    @Test(arguments: [
        ("", "Type a name first."),
        (" \n", "Type a name first."),
        (String(repeating: "a", count: 65), "That name is too long. Try a shorter one.")
    ])
    func aNameThatWontDoSaysWhyAndLogsNothing(name: String, expectedWords: String) async throws {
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
                var actualWords: String?
                let sut = WatchHomeView()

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
                        try view.find(button: "Other").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "painName").textField().setInput(name)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Log it").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualWords = try view.find(viewWithAccessibilityIdentifier: "painNameProblem").text().string()
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(actualWords == expectedWords)
                #expect(kept.isEmpty)
                verify(announcements).announce(.value(expectedWords)).called(.once)
                verify(announcements).announce(.any).called(.once)
            }
        }
    }

    @Test(arguments: [[], ["Joint pain"], ["Other"]])
    func cancelAtAnyStepLogsNothing(taps: [String]) async throws {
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

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    for title in taps + ["Cancel"] {
                        try await sut.inspection.inspect { view in
                            try view.find(WatchPainKindPicker.self).find(button: title).tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        closed = (try? view.find(WatchPainKindPicker.self)) == nil
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(closed == true)
                #expect(kept.isEmpty)
                verify(session).transferUserInfo(.any).called(.never)
            }
        }
    }

    @Test(arguments: [[], ["Joint pain"], ["Other"]])
    func theSystemsCloseAtAnyStepLogsNothing(taps: [String]) async throws {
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

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    for title in taps {
                        try await sut.inspection.inspect { view in
                            try view.find(WatchPainKindPicker.self).find(button: title).tap()
                        }
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.Sheet.self).dismiss()
                    }
                    try await sut.inspection.inspect { view in
                        closed = (try? view.find(WatchPainKindPicker.self)) == nil
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(closed == true)
                #expect(kept.isEmpty)
                verify(session).transferUserInfo(.any).called(.never)
            }
        }
    }

    @Test func theSheetOpensAtTheFirstQuestionWithNoNameEachTime() async throws {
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
                let expectedChoice = WatchPainKindPicker.Choice()
                var actualChoice: WatchPainKindPicker.Choice?
                let sut = WatchHomeView()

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
                        try view.find(button: "Other").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "painName").textField().setInput("Sinus pain")
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Cancel").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logAnotherKind").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualChoice = try view.find(WatchPainKindPicker.self).actualView().choice
                    }
                }
                #expect(actualChoice == expectedChoice)
            }
        }
    }

    @Test func aNewNameClearsWhatWasWrongWithTheLast() {
        var sut = WatchPainKindPicker.Choice(step: .name(.empty), name: "")

        sut.name = "Sinus pain"

        #expect(sut.step == .name(nil))
    }
}
#endif
