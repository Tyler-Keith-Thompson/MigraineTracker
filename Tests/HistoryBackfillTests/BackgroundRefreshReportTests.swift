import Afluent
import AfluentTesting
import BarometerService
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import PressureHistory
import PressureUnits
import Synchronization
import Testing
import WatchTransfer
@testable import HistoryBackfill

// A background refresh as the app sets it up: the real schedule with the real report sender as the
// work after its fill, over a mocked scheduler, fill and watch session.
@Suite(.timeLimit(.minutes(1)))
struct BackgroundRefreshReportTests {
    // The session holds the report until the test lets it go: a refresh that told the system it was
    // done before then would leave the report with an app about to be suspended.
    @Test func aBackgroundRefreshSendsItsReportWithItsRiskBeforeItTellsTheSystemItIsDone() async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            Container.pressureHistoryStore.useProduction()
            let history = Container.pressureHistoryStore()
            let registered = SingleValueSubject<@Sendable (any BackgroundRefreshTask) -> Void>()
            let scheduler = MockBackgroundTaskScheduler()
            given(scheduler).register(.any, handler: .any).willProduce { _, handler in
                try? registered.send(handler)
                return true
            }
            given(scheduler).submit(.any, after: .any).willReturn()
            Container.backgroundTaskScheduler.register { scheduler }
            let weatherFill = MockWeatherFill()
            given(weatherFill).fill(until: .any).willProduce { _ in
                DeferredTask {
                    try await history.append([reading]).execute()
                    return WeatherFillResult.filled(hours: 1)
                }
                .eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { weatherFill }
            Container.historyBackfillClock.register { AnyClock(ImmediateClock()) }
            Container.weatherFillSchedule.useProduction()
            Container.pressureReportSender.useProduction()
            let steps = Mutex<[String]>([])
            let sending = SingleValueSubject<[String: Data]>()
            let release = SingleValueSubject<Void>()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask {
                    try? sending.send(context)
                    try await release.execute()
                    steps.withLock { $0.append("context") }
                }
                .eraseToAnyUnitOfWork()
            }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in
                DeferredTask { steps.withLock { $0.append("face") } }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { kind }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { wallClock }
            let completed = SingleValueSubject<Bool>()
            let task = MockBackgroundRefreshTask()
            given(task).setExpirationHandler(.any).willReturn()
            given(task).setTaskCompleted(success: .any).willProduce { success in
                steps.withLock { $0.append("done") }
                try? completed.send(success)
            }
            let risks = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let expected = PressureReport(
                pressure: reading.pressure,
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .high,
                sentAt: hour.addingTimeInterval(600)
            )
            let reports = Container.pressureReportSender()
            let sut = Container.weatherFillSchedule()
            sut.registerBackgroundFill(
                identifier: "io.github.example.weatherfill",
                beforeFill: { DeferredTask {}.eraseToAnyUnitOfWork() },
                afterFill: { reports.send(after: DeferredTask { risks }.eraseToAnyUnitOfWork()) }
            )
            let refresh = try await registered.execute()

            refresh(task)
            let actual = try PressureReport(applicationContext: try await sending.execute())
            let doneEarly = (try? await wait(until: steps.withLock { !$0.isEmpty }, timeout: .milliseconds(200))) != nil
            try release.send()
            let succeeded = try await completed.execute()

            #expect(actual == expected)
            #expect(!doneEarly)
            #expect(succeeded)
            #expect(steps.withLock { $0 } == ["context", "face", "done"])
        }
    }
}
