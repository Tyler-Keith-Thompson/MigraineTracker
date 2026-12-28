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

// The watch's screen with its services real: the report receiver, the recorder and the migraine
// sender run over a mocked watch session (the iPhone's contexts through a stream the test yields into,
// each transfer answered at once or yielded into a stream the test reads), the migraine log in memory
// and Undo's clock a test clock. The barometer is mocked, its readings through a continuation the
// test is handed when the screen starts reading, and the wall clock fixed. A test that sends a report
// runs the receiver as the watch app does at launch, and ends it before the test ends. Where the
// screen's answer has no gate of its own, the test polls the inspection with `wait(until:timeout:)`.
// 2026-12-15T15:00Z is 1_797_346_800.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)), .hostedViewsGone)
struct WatchHomeViewTests {
    @Test func beforeAnythingArrivesTheFigureIsAPlaceholder() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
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
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                Container.migraineLogClock.register { MockWallClock() }
                Container.announcementService.useProduction()
                let expectedFigure = "--"
                let expectedLabel = "Pressure not read yet"
                let sut = WatchHomeView()
                var actualLabel: String?

                try await ViewHosting.host(sut.environment(\.scenePhase, .active)) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedFigure)
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
            }
        }
    }

    @Test func theWatchsBarometerShowsAloneBeforeTheIPhonesReport() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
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
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_346_800))
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedLabel = "Air pressure 24.91 inches of mercury, by your watch's barometer"
                let expectedNote = "Sea-level pressure shows once your iPhone sends it."
                let sut = WatchHomeView()
                let inspection = sut.inspection
                var actualLabel: String?

                try await ViewHosting.host(sut.environment(\.scenePhase, .active).environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedNote) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
            }
        }
    }

    @Test func theIPhonesReportShowsWithItsTrendAndTheWatchsBarometerUnderIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let reading = PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: hour.addingTimeInterval(1_200),
                    source: .barometer
                )
                let report = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    threeHourChange: Measurement(value: -2.44, unit: .hectopascals),
                    unit: .hectopascals
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour.addingTimeInterval(1_200))
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let receiver = Container.pressureReportReceiver()
                let receiving = Task { await receiver.run() }
                let expectedLabel = "Sea-level pressure 1018 hectopascals, at 3:00\u{202F}PM"
                let expectedTrend = "Pressure falling fast, -2.4 hectopascals in 3 hours"
                let expectedLocal = "Here, by your watch: 844 hPa"
                let sut = WatchHomeView()
                let inspection = sut.inspection
                var actualLabel: String?
                var actualTrend: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    context.yield(report.applicationContext)
                    continuation.yield(reading)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedLocal) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                        actualTrend = try view.find(viewWithAccessibilityIdentifier: "pressureTendency").accessibilityLabel().string()
                    }
                }
                context.finish()
                await receiving.value

                #expect(actualLabel == expectedLabel)
                #expect(actualTrend == expectedTrend)
            }
        }
    }

    // The report waits in the session's context from before the screen appears, as one the iPhone
    // sent while the watch app wasn't running does.
    @Test func aReportOlderThanThreeHoursSaysHowOldItIs() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let report = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    threeHourChange: nil,
                    unit: .inchesOfMercury
                )
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { $0.finish(throwing: .unavailable) })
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
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour.addingTimeInterval(5 * 3_600))
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let receiver = Container.pressureReportReceiver()
                let receiving = Task { await receiver.run() }
                let expectedCaption = "Weather from 5 hours ago"
                let expectedLabel = "Sea-level pressure 30.06 inches of mercury, weather from 5 hours ago"
                let sut = WatchHomeView()
                let inspection = sut.inspection
                var actualLabel: String?
                var saysWhenSent: Bool?

                try await ViewHosting.host(sut.environment(\.scenePhase, .active).environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedCaption) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                        saysWhenSent = (try? view.find(viewWithAccessibilityIdentifier: "reportSent")) != nil
                    }
                }
                context.finish()
                await receiving.value

                #expect(actualLabel == expectedLabel)
                #expect(saysWhenSent == false)
            }
        }
    }

    @Test func theWeathersAgeAndWhenTheIPhoneSentItAreApart() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let report = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    threeHourChange: nil,
                    unit: .inchesOfMercury,
                    sentAt: hour.addingTimeInterval(3 * 3_600)
                )
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { $0.finish(throwing: .unavailable) })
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
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour.addingTimeInterval(5 * 3_600))
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let receiver = Container.pressureReportReceiver()
                let receiving = Task { await receiver.run() }
                let expectedCaption = "Weather from 5 hours ago"
                let expectedLabel = "Sea-level pressure 30.06 inches of mercury, weather from 5 hours ago"
                let expectedSent = "Sent by your iPhone 2 hours ago"
                let sut = WatchHomeView()
                let inspection = sut.inspection
                var actualLabel: String?
                var actualSent: String?
                var actualSentLabel: String?

                try await ViewHosting.host(sut.environment(\.scenePhase, .active).environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedCaption) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                        let sent = try view.find(viewWithAccessibilityIdentifier: "reportSent")
                        actualSent = try sent.text().string()
                        actualSentLabel = try sent.accessibilityLabel().string()
                    }
                }
                context.finish()
                await receiving.value

                #expect(actualLabel == expectedLabel)
                #expect(actualSent == expectedSent)
                #expect(actualSentLabel == expectedSent)
            }
        }
    }

    @Test func theReportsRiskShowsAsABadgeNamingItsKind() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let report = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    threeHourChange: Measurement(value: -2.44, unit: .hectopascals),
                    unit: .hectopascals,
                    risk: .high,
                    mainKind: .headache
                )
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { $0.finish(throwing: .unavailable) })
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
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour.addingTimeInterval(1_200))
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let receiver = Container.pressureReportReceiver()
                let receiving = Task { await receiver.run() }
                let expectedTitle = "High headache risk"
                let expectedLabel = "High headache risk for the next 24 hours"
                let sut = WatchHomeView()
                let inspection = sut.inspection
                var actualLabel: String?

                try await ViewHosting.host(sut.environment(\.scenePhase, .active).environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "migraineRisk").accessibilityLabel().string()
                    }
                }
                context.finish()
                await receiving.value

                #expect(actualLabel == expectedLabel)
            }
        }
    }

    // The screen, WatchReadings and the recorder together: the readings at 0 and 1 seconds share a
    // minute, so only the first goes, and the batch of two is short of ten, so it goes as the screen
    // goes away and ends the recording.
    @Test func theFirstReadingOfEachMinuteGoesToTheIPhoneWhenTheScreenGoesAway() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let minute = Date(timeIntervalSince1970: 1_797_346_800)
                let readings = [(0.0, 84.36), (1, 84.5), (61, 84.7)].map { seconds, kilopascals in
                    PressureReading(
                        pressure: Measurement(value: kilopascals, unit: .kilopascals),
                        timestamp: minute.addingTimeInterval(seconds),
                        source: .barometer
                    )
                }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                let (contexts, _) = AsyncStream<[String: Data]>.makeStream()
                let (transfers, transfer) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { userInfo in
                    DeferredTask { transfer.yield(userInfo) }.eraseToAnyUnitOfWork()
                }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                let clock = MockWallClock()
                given(clock).now.willReturn(minute)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let lastShown = "Air pressure 25.01 inches of mercury, by your watch's barometer"
                let expected = [PressureReadingBatch(readings: [readings[0], readings[2]])]
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(sut.environment(\.scenePhase, .active).environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    for reading in readings {
                        continuation.yield(reading)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityLabel: lastShown) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                var sent = transfers.makeAsyncIterator()
                let actual = [try PressureReadingBatch(userInfo: try #require(await sent.next()))]

                #expect(actual == expected)
                verify(session).transferUserInfo(.any).called(.once)
            }
        }
    }

    // A report is waiting, and the barometer would answer, but the screen asks for neither.
    @Test func nothingIsReadWhileTheAppIsntInFront() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let report = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                    threeHourChange: nil,
                    unit: .hectopascals
                )
                let barometerService = MockBarometerService()
                Container.barometerService.register { barometerService }
                let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
                context.yield(report.applicationContext)
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                Container.migraineLogClock.register { MockWallClock() }
                Container.announcementService.useProduction()
                let receiver = Container.pressureReportReceiver()
                let receiving = Task { await receiver.run() }
                var kept = receiver.reports().makeAsyncIterator()
                _ = await kept.next()
                let expectedFigure = "--"
                let sut = WatchHomeView()

                try await ViewHosting.host(sut.environment(\.scenePhase, .inactive)) {
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedFigure)
                    }
                }
                context.finish()
                await receiving.value

                verify(barometerService).readings().called(.never)
                verify(session).transferUserInfo(.any).called(.never)
            }
        }
    }

    @Test func tappingTheButtonLogsAMigraineAndSaysWhen() async throws {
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
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let expectedWords = "Migraine logged at 3:00\u{202F}PM"
                let expectedStarts = [hour]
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
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualStarts = kept.map(\.start)

                #expect(actualStarts == expectedStarts)
            }
        }
    }

    // The iPhone's report names joint pain in the knees as the main kind: the button says so, and a
    // tap logs it, with words that name it.
    @Test func theButtonLogsTheMainKindTheIPhonesReportNames() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let report = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    threeHourChange: nil,
                    unit: .hectopascals,
                    mainKind: .jointPain(.knees)
                )
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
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
                let receiver = Container.pressureReportReceiver()
                let receiving = Task { await receiver.run() }
                let expectedButton = "I have joint pain in my knees"
                let expectedWords = "Joint pain in the knees logged at 3:00\u{202F}PM"
                let expectedKinds: [PainKind] = [.jointPain(.knees)]
                let sut = WatchHomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    context.yield(report.applicationContext)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: expectedButton) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "logMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                context.finish()
                await receiving.value
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                let actualKinds = kept.map(\.kind)

                #expect(actualKinds == expectedKinds)
            }
        }
    }
}
#endif
