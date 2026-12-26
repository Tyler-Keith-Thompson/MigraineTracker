import Afluent
import AfluentTesting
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

// The iPhone's report sender when it is asked for a report rather than told of a fill: by a background
// refresh, with the risks it worked out, and to answer the watch.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportNewestTests {
    @Test func theBackgroundReportCarriesTheRiskJustWorkedOut() async throws {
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
            verify(session).updateApplicationContext(.any).called(.once)
        }
    }

    @Test func risksThatCannotBeWorkedOutLeaveTheLevelSentLast() async throws {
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
            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute()
            try await sut.send(after: DeferredTask { .unavailable }.eraseToAnyUnitOfWork()).execute()
            let actual = try await sut.newestReport().execute()

            #expect(actual?.risk == .high)
            verify(session).updateApplicationContext(.any).called(.once)
        }
    }

    @Test func anAssessmentThatThrowsSendsNothing() async throws {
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
            let expected = PressureHistoryError.cannotFetch

            let sut = Container.pressureReportSender()

            await #expect(throws: expected) {
                try await sut.send(after: DeferredTask { throw expected }.eraseToAnyUnitOfWork()).execute()
            }
            verify(session).updateApplicationContext(.any).called(.never)
        }
    }

    @Test func aReportThatDiffersOnlyInWhenItIsSentIsNotSentAgain() async throws {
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
            let expected = hour.addingTimeInterval(900)

            let sut = Container.pressureReportSender()
            _ = try await sut.newestReport().execute()
            now.withLock { $0 = expected }
            let actual = try await sut.newestReport().execute()

            #expect(actual?.sentAt == expected)
            verify(session).updateApplicationContext(.any).called(.once)
        }
    }

    // The app's loop, its background refresh and the answers to the watch each resolve the sender.
    @Test func everyCallerSendsThroughOneSender() async throws {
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

            _ = try await Container.pressureReportSender().newestReport().execute()
            _ = try await Container.pressureReportSender().newestReport().execute()

            verify(session).updateApplicationContext(.any).called(.once)
        }
    }

    @Test func aReportTheSessionRefusesStillAnswers() async throws {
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
            given(session).updateApplicationContext(.any).willProduce { _ in
                DeferredTask { throw WatchSessionError.contextNotUpdated }.eraseToAnyUnitOfWork()
            }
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
            let expected = PressureReport(
                pressure: Measurement(value: 1_017.5, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
                unit: .hectopascals
            ).sent(at: hour.addingTimeInterval(600))

            let sut = Container.pressureReportSender()
            let actual = try await sut.newestReport().execute()

            #expect(actual == expected)
        }
    }

    @Test(arguments: [Result<[PressureReading], PressureHistoryError>.success([]), .failure(.cannotFetch)])
    func aHistoryWithoutWeatherOrThatCannotBeReadHasNoReport(readings: Result<[PressureReading], PressureHistoryError>) async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { try readings.get() }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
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
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_346_800))
            Container.migraineLogClock.register { clock }

            let sut = Container.pressureReportSender()
            let actual = try await sut.newestReport().execute()

            #expect(actual == nil)
        }
    }

    // The first report waits in the session while the second is asked for, with a newer reading.
    @Test func aReportWaitsForTheOneBeforeItToBeSent() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let first = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            let second = PressureReading(pressure: Measurement(value: 1_016, unit: .hectopascals), timestamp: hour, source: .weather)
            let reads = Mutex(0)
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask {
                    let read = reads.withLock { reads in
                        reads += 1
                        return reads
                    }
                    return [read == 1 ? first : second]
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            let started = SingleValueSubject<Void>()
            let release = SingleValueSubject<Void>()
            let sent = Mutex<[[String: Data]]>([])
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask {
                    try? started.send()
                    try await release.execute()
                    sent.withLock { $0.append(context) }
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
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let expected = [first, second].map { reading in
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour).applicationContext
            }

            let sut = Container.pressureReportSender()
            let one = Task { _ = try await sut.newestReport().execute() }
            try await started.execute()
            let other = Task { _ = try await sut.newestReport().execute() }
            let overtaken = (try? await wait(until: reads.withLock { $0 } > 1, timeout: .milliseconds(200))) != nil
            try release.send()
            try await one.value
            try await other.value

            #expect(!overtaken)
            #expect(sent.withLock { $0 } == expected)
        }
    }

    // As when a background refresh runs out of time.
    @Test func aSendTheSessionNeverTakesEndsWhenCancelled() async throws {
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
            let started = SingleValueSubject<Void>()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 1 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in
                DeferredTask {
                    try? started.send()
                    try await SingleValueSubject<Void>().execute()
                }
                .eraseToAnyUnitOfWork()
            }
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
            let sending = Task { try await sut.send(after: DeferredTask { high }.eraseToAnyUnitOfWork()).execute() }
            try await started.execute()
            sending.cancel()

            await #expect(throws: CancellationError.self) {
                try await sending.value
            }
        }
    }
}
