import Afluent
import BarometerService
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

// Which reports the iPhone pushes to the watch face with priority: against the real history, kept in
// memory, 1020 hPa at 12:00 and 1017.5 hPa at 15:00, with the session, the clock and the picks mocked.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportPriorityTests {
    @Test func aReportThatChangesWhatTheFaceShowsGoesWithPriorityAndAsTheContext() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let high = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let expected = PressureReport(
                pressure: Measurement(value: 1_017.5, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
                unit: .hectopascals,
                risk: .high
            ).sent(at: hour.addingTimeInterval(600)).applicationContext

            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()

            verify(session).updateApplicationContext(.value(expected)).called(.once)
            verify(session).transferCurrentComplicationUserInfo(.value(expected)).called(.once)
        }
    }

    // The second is an hour on, with the same change over its three hours.
    @Test func aReportThatLeavesTheFaceAsItWasGoesAsTheContextAlone() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(4_200))
            Container.migraineLogClock.register { clock }
            let high = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-2 * 3_600),
                    source: .weather
                ),
                PressureReading(
                    pressure: Measurement(value: 1_017.5, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(3_600),
                    source: .weather
                )
            ]).execute()

            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()

            verify(session).updateApplicationContext(.any).called(2)
            verify(session).transferCurrentComplicationUserInfo(.any).called(.once)
        }
    }

    @Test func anotherRiskLevelGoesWithPriority() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let high = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let expected = PressureReport(
                pressure: Measurement(value: 1_017.5, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
                unit: .hectopascals
            ).sent(at: hour.addingTimeInterval(600)).applicationContext

            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()
            try await sut.send(after: DeferredTask { .assessed([PainKind.migraine.category: .noRecentWeather]) }.eraseToAnyUnitOfWork()).execute()

            verify(session).transferCurrentComplicationUserInfo(.any).called(2)
            verify(session).transferCurrentComplicationUserInfo(.value(expected)).called(.once)
        }
    }

    @Test func withNoBudgetLeftTheReportGoesAsTheContextAloneAndToTheFaceOnceThereIsSome() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let budget = Mutex(0)
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { budget.withLock { $0 } }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let high = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()
            verify(session).updateApplicationContext(.any).called(.once)
            verify(session).transferCurrentComplicationUserInfo(.any).called(.never)
            budget.withLock { $0 = 1 }

            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()

            verify(session).updateApplicationContext(.any).called(.once)
            verify(session).transferCurrentComplicationUserInfo(.any).called(.once)
        }
    }

    // Pushed, it would take the risk off the face until the launch has worked it out.
    @Test func beforeTheFirstRisksOfALaunchTheReportGoesAsTheContextAlone() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let sut = Container.pressureReportSender()
            _ = try await sut.newestReport().execute()

            verify(session).updateApplicationContext(.any).called(.once)
            verify(session).transferCurrentComplicationUserInfo(.any).called(.never)
        }
    }

    @Test func aReportTheLastLaunchSentIsNotPushedToTheFaceAgain() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let last = PressureReport(
                pressure: Measurement(value: 1_017.5, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
                unit: .hectopascals,
                risk: .high
            ).sent(at: hour).applicationContext
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { last }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let high = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()

            verify(session).updateApplicationContext(.any).called(.once)
            verify(session).transferCurrentComplicationUserInfo(.any).called(.never)
        }
    }

    // The change over three hours is -2.5 hPa both times, so only the age of what the face shows differs.
    // At three hours exactly the face still shows no age.
    @Test(arguments: [(0.0, 1), (1.0, 2)])
    func newerWeatherGoesWithPriorityOnceTheFacesIsOverThreeHoursOld(seconds: TimeInterval, transfers: Int) async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let now = Mutex(hour.addingTimeInterval(600))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let high = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_015, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(3 * 3_600),
                    source: .weather
                )
            ]).execute()
            now.withLock { $0 = hour.addingTimeInterval(3 * 3_600 + seconds) }

            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()

            verify(session).updateApplicationContext(.any).called(2)
            verify(session).transferCurrentComplicationUserInfo(.any).called(.exactly(transfers))
        }
    }

    // The third finds the face showing the report the second pushed.
    @Test func aPriorityTransferThatFailsIsTriedAgain() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let tries = Mutex(0)
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in
                DeferredTask {
                    guard tries.withLock({ tries in
                        tries += 1
                        return tries > 1
                    }) else { throw WatchSessionError.notActivated }
                }
                .eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let high = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()

            verify(session).updateApplicationContext(.any).called(.once)
            verify(session).transferCurrentComplicationUserInfo(.any).called(2)
        }
    }

    // A face told of a report the watch app has no context of would go back to the older one.
    @Test(arguments: [WatchSessionError.contextNotUpdated, .counterpartUnavailable, .notActivated])
    func aContextThatIsRefusedPushesNothingToTheFace(error: WatchSessionError) async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask { throw error }.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let high = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()

            verify(session).transferCurrentComplicationUserInfo(.any).called(.never)
        }
    }

    @Test func aBudgetThatCannotBeReadLeavesTheContextSent() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce {
                DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork()
            }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let high = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()

            verify(session).updateApplicationContext(.any).called(.once)
            verify(session).transferCurrentComplicationUserInfo(.any).called(.never)
        }
    }

    @Test func aLastContextThatHoldsNoReportCountsAsNoneShown() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_017.5, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { ["pressure": Data([1])] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            given(session).transferCurrentComplicationUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let high = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))])
            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()

            verify(session).transferCurrentComplicationUserInfo(.any).called(.once)
        }
    }
}
