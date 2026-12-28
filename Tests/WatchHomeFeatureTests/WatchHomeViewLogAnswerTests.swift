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

// How the watch answers a tap on the log button: what comes into view, what the button says and
// refuses, the question before a repeated log, and what VoiceOver says. The services are real over a
// mocked watch session, as in WatchHomeViewTests.swift, which says more. 2026-12-15T15:00Z is
// 1_797_346_800.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)), .hostedViewsGone)
struct WatchHomeViewLogAnswerTests {
    // The badge pushes the button down, as a high risk does. What is in view comes from SwiftUI's own
    // report of the scroll view, awaited rather than polled for: `wait(until:)` keeps the main thread
    // too busy for the scroll to run. A screen that never scrolls runs into the time limit.
    @Test(arguments: [DynamicTypeSize.large, .accessibility3])
    func aLoggedMigrainesConfirmationComesIntoViewWithoutTheDigitalCrown(dynamicTypeSize: DynamicTypeSize) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let report = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    threeHourChange: Measurement(value: -2.44, unit: .hectopascals),
                    unit: .hectopascals,
                    risk: .high,
                    mainKind: .migraine
                )
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
                context.yield(report.applicationContext)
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
                let receiver = Container.pressureReportReceiver()
                let receiving = Task { await receiver.run() }
                let (visibleParts, changes) = AsyncStream<[WatchHomeView.Part]>.makeStream()
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.dynamicTypeSize, dynamicTypeSize)
                        .onScrollTargetVisibilityChange(idType: WatchHomeView.Part.self, threshold: 0.99) { parts in
                            changes.yield(parts)
                        }
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "migraineRisk") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    // Its confirmation is taller, so the button is cut off until the screen scrolls to it.
                    _ = await visibleParts.first { @Sendable in !$0.contains(.logButton) }
                    let shown = await visibleParts.first { @Sendable in $0.contains(.logButton) }

                    #expect(shown != nil)
                }
                context.finish()
                await receiving.value
            }
        }
    }

    @Test(arguments: [DynamicTypeSize.large, .accessibility3])
    func aFailedSavesWordsComeIntoViewWithoutTheDigitalCrown(dynamicTypeSize: DynamicTypeSize) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let report = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    threeHourChange: Measurement(value: -2.44, unit: .hectopascals),
                    unit: .hectopascals,
                    risk: .high,
                    mainKind: .migraine
                )
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
                context.yield(report.applicationContext)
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
                Container.announcementService.useProduction()
                let receiver = Container.pressureReportReceiver()
                let receiving = Task { await receiver.run() }
                let (visibleParts, changes) = AsyncStream<[WatchHomeView.Part]>.makeStream()
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.dynamicTypeSize, dynamicTypeSize)
                        .onScrollTargetVisibilityChange(idType: WatchHomeView.Part.self, threshold: 0.99) { parts in
                            changes.yield(parts)
                        }
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "migraineRisk") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    let shown = await visibleParts.first { @Sendable in $0.contains(.logWords) }

                    #expect(shown != nil)
                }
                context.finish()
                await receiving.value
            }
        }
    }

    // The risk's badge comes while the second save runs and pushes the words down, or they would come
    // back where the first failure's scroll left them, in view without another.
    @Test(arguments: [DynamicTypeSize.large, .accessibility3])
    func aSecondFailedSavesWordsComeBackIntoViewWithoutTheDigitalCrown(dynamicTypeSize: DynamicTypeSize) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let report = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    threeHourChange: Measurement(value: -2.44, unit: .hectopascals),
                    unit: .hectopascals,
                    risk: nil,
                    mainKind: .migraine
                )
                let laterReport = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    threeHourChange: Measurement(value: -2.44, unit: .hectopascals),
                    unit: .hectopascals,
                    risk: .high,
                    mainKind: .migraine
                )
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
                context.yield(report.applicationContext)
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                let migraineLog = MockMigraineLogStore()
                let saves = Mutex(0)
                let release = SingleValueSubject<Void>()
                given(migraineLog).append(.any).willProduce { _ in
                    DeferredTask {
                        let save = saves.withLock { count in
                            count += 1
                            return count
                        }
                        if save > 1 { try await release.execute() }
                        throw MigraineLogError.cannotSave
                    }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                let undoClock = TestClock()
                Container.watchTransferClock.register { AnyClock(undoClock) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let receiver = Container.pressureReportReceiver()
                let receiving = Task { await receiver.run() }
                let (visibleParts, changes) = AsyncStream<[WatchHomeView.Part]>.makeStream()
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.dynamicTypeSize, dynamicTypeSize)
                        .onScrollTargetVisibilityChange(idType: WatchHomeView.Part.self, threshold: 0.99) { parts in
                            changes.yield(parts)
                        }
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "pressureTendency")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    _ = await visibleParts.first { @Sendable in $0.contains(.logWords) }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    // The words go while the second save runs.
                    _ = await visibleParts.first { @Sendable in !$0.contains(.logWords) }
                    context.yield(laterReport.applicationContext)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "migraineRisk") }) != nil,
                        timeout: .seconds(5)
                    )
                    try release.send()
                    let shown = await visibleParts.first { @Sendable in $0.contains(.logWords) }

                    #expect(shown != nil)
                }
                context.finish()
                await receiving.value
            }
        }
    }

    @Test func theButtonSaysWhatItLoggedAndLogsNothingMoreUntilUndosTimeRunsOut() async throws {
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
                let expectedWords = "Migraine logged at 3:00\u{202F}PM"
                let expectedStarts = [hour]
                var actualLabel: String?
                var actualSecondTapRefused: Bool?
                var actualWordsUnderTheButton: Bool?
                var actualWordsAfter: String?
                var actualButtonAfter: String?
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
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let button = try view.find(viewWithAccessibilityIdentifier: "logMigraine").button()
                        actualLabel = try button.accessibilityLabel().string()
                        actualSecondTapRefused = (try? button.tap()) == nil
                        actualWordsUnderTheButton = (try? view.find(viewWithAccessibilityIdentifier: "migraineLog")) != nil
                    }
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: WatchLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualWordsAfter = try view.find(viewWithAccessibilityIdentifier: "migraineLog").text().string()
                        actualButtonAfter = try view.find(viewWithAccessibilityIdentifier: "logMigraine").accessibilityLabel().string()
                    }
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualStarts = kept.map(\.start)

                #expect(actualLabel == expectedWords)
                #expect(actualSecondTapRefused == true)
                #expect(actualWordsUnderTheButton == false)
                #expect(actualWordsAfter == expectedWords)
                #expect(actualButtonAfter == "I have a migraine")
                #expect(actualStarts == expectedStarts)
            }
        }
    }

    @Test func aTapOnceUndosTimeRanOutAsksAndCancelLogsNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let second = hour.addingTimeInterval(60)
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
                let expectedTitle = "You logged a migraine at 3:00\u{202F}PM. Log another?"
                let expectedStarts = [hour]
                var actualTitle: String?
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
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: WatchLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) == nil,
                        timeout: .seconds(5)
                    )
                    now.withLock { $0 = second }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    // The sheet shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(WatchPainKindPicker.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let sheet = try view.find(WatchPainKindPicker.self)
                        actualTitle = try sheet.find(viewWithAccessibilityIdentifier: "painKindQuestion").text().string()
                        try sheet.find(button: "Cancel").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(WatchPainKindPicker.self) }) == nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualStarts = kept.map(\.start)

                #expect(actualTitle == expectedTitle)
                #expect(actualStarts == expectedStarts)
            }
        }
    }

    @Test func logAnotherLogsOneMore() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let second = hour.addingTimeInterval(60)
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
                let secondWords = "Migraine logged at 3:01\u{202F}PM"
                let expectedStarts = [hour, second]
                var actualTitle: String?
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
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: WatchLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) == nil,
                        timeout: .seconds(5)
                    )
                    now.withLock { $0 = second }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    // The sheet shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(WatchPainKindPicker.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let sheet = try view.find(WatchPainKindPicker.self)
                        actualTitle = try sheet.find(viewWithAccessibilityIdentifier: "painKindQuestion").text().string()
                        try sheet.find(button: "Log another").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: secondWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualStarts = kept.map(\.start)

                #expect(actualTitle != nil)
                #expect(actualStarts == expectedStarts)
            }
        }
    }

    @Test func aTapMoreThanTwoHoursAfterTheLastLogsWithoutAsking() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let second = hour.addingTimeInterval(7_201)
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
                let secondWords = "Migraine logged at 5:00\u{202F}PM"
                let expectedStarts = [hour, second]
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
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: WatchLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) == nil,
                        timeout: .seconds(5)
                    )
                    now.withLock { $0 = second }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: secondWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualStarts = kept.map(\.start)

                #expect(actualStarts == expectedStarts)
            }
        }
    }

    @Test func voiceOverSaysAMigraineWasLoggedOnceThoughUndosTimeRunsOut() async throws {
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
                let expectedWords = "Migraine logged at 3:00\u{202F}PM"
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
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: WatchLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) == nil,
                        timeout: .seconds(5)
                    )
                }

                verify(announcements).announce(.value(expectedWords)).called(.once)
                verify(announcements).announce(.any).called(.once)
            }
        }
    }

    @Test func voiceOverSaysAMigraineWasRemoved() async throws {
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
                let expectedWords = "Migraine removed"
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
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "undoMigraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "undoMigraine").button().tap()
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

    @Test func voiceOverSaysAMigraineWasNotSaved() async throws {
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
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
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

    // The entry's fields don't matter to what a tap feels like.
    @Test func aSavedEntryFeelsLikeSuccessAndAFailedSaveLikeAnError() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_346_800))
        let states: [WatchLogState] = [
            .ready, .saving(entry), .logged(entry), .kept(entry), .removing(entry), .removed(entry), .notRemoved(entry), .failed(entry)
        ]
        let expected: [SensoryFeedback?] = [nil, nil, .success, nil, nil, nil, nil, .error]

        let actual = states.map(\.feedback)

        #expect(actual == expected)
    }
}
#endif
