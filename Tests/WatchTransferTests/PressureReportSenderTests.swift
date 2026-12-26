import Afluent
import BarometerService
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import PressureHistory
import PressureUnits
import Testing
import WatchTransfer

// The iPhone's report sender against the real pressure history, kept in memory, or a mocked one where
// a test steers a failure, with the session and the clock mocked, and the unit and the main kind
// mocked with picks that end at once, or real, in defaults of the test's own, where a test picks one. Each test sends what
// the fills stored through a subject and finishes it, so `run` returns once it has answered every
// fill, or cancels the run once it has seen what it waits for.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportSenderTests {
    // 1020 hPa at 12:00 and 1017.5 hPa at 15:00, read at 15:20.
    @Test func theReportTheHistoryHoldsGoesToTheWatchAtOnce() async throws {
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
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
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
            given(clock).now.willReturn(hour.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            fills.send(completion: .finished)
            let expected = PressureReport(
                pressure: Measurement(value: 1_017.5, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: Measurement(value: -2.5, unit: .hectopascals),
                unit: .hectopascals
            ).sent(at: hour.addingTimeInterval(20 * 60)).applicationContext

            let sut = Container.pressureReportSender()
            await sut.run(after: stored, risks: AsyncStream { $0.finish() })

            verify(session).updateApplicationContext(.value(expected)).called(.once)
            verify(session).updateApplicationContext(.any).called(.once)
        }
    }

    @Test func eachFillThatChangesTheReportSendsTheNewOne() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let first = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            let second = PressureReading(
                pressure: Measurement(value: 1_016, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(3_600),
                source: .weather
            )
            try await Container.pressureHistoryStore().append([first]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(2 * 3_600))
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let expected = [
                PressureReport(pressure: first.pressure, timestamp: hour, threeHourChange: nil, unit: .inchesOfMercury)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext,
                PressureReport(
                    pressure: second.pressure,
                    timestamp: second.timestamp,
                    threeHourChange: nil,
                    unit: .inchesOfMercury
                ).sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext
            ]

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: AsyncStream { $0.finish() }) }
            var reports = sent.makeAsyncIterator()
            let actualFirst = await reports.next()
            try await Container.pressureHistoryStore().append([second]).execute()
            fills.send([second])
            let actualSecond = await reports.next()
            fills.send(completion: .finished)
            await running.value

            #expect([actualFirst, actualSecond] == expected)
        }
    }

    @Test func aFillThatLeavesTheReportAsItWasSendsNothingMore() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            fills.send([reading])
            fills.send([reading])
            fills.send(completion: .finished)

            let sut = Container.pressureReportSender()
            await sut.run(after: stored, risks: AsyncStream { $0.finish() })

            verify(session).updateApplicationContext(.any).called(.once)
        }
    }

    @Test func aNewUnitSendsTheReportAgainInIt() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            fills.send([reading])
            fills.send(completion: .finished)
            let expected = PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                .sent(at: hour).applicationContext

            let sut = Container.pressureReportSender()
            await sut.run(after: stored, risks: AsyncStream { $0.finish() })

            verify(session).updateApplicationContext(.any).called(.exactly(2))
            verify(session).updateApplicationContext(.value(expected)).called(.once)
        }
    }

    @Test func aHistoryWithNoWeatherReadingSendsNothing() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 843, unit: .hectopascals), timestamp: hour, source: .barometer)
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            fills.send(completion: .finished)

            let sut = Container.pressureReportSender()
            await sut.run(after: stored, risks: AsyncStream { $0.finish() })

            verify(session).updateApplicationContext(.any).called(.never)
        }
    }

    @Test func theHistoryIsReadOverThe25HoursBeforeNow() async {
        await withTestContainer {
            Container.pressureReportSender.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            fills.send(completion: .finished)
            let expected = DateInterval(start: now.addingTimeInterval(-25 * 3_600), end: now)

            let sut = Container.pressureReportSender()
            await sut.run(after: stored, risks: AsyncStream { $0.finish() })

            verify(history).readings(in: .value(expected)).called(.once)
        }
    }

    // A reading taken in the hours the read leaves out can't be the newest.
    @Test func aReadingFromBeforeThe25HoursIsLeftOut() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-25 * 3_600 - 1),
                    source: .weather
                )
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            fills.send(completion: .finished)

            let sut = Container.pressureReportSender()
            await sut.run(after: stored, risks: AsyncStream { $0.finish() })

            verify(session).updateApplicationContext(.any).called(.never)
        }
    }

    @Test func aReadThatFailsIsTriedAgainAtTheNextFill() async {
        await withTestContainer {
            Container.pressureReportSender.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any)
                .willProduce { _ in DeferredTask<[PressureReading]> { throw PressureHistoryError.dataKeyUnavailable }.eraseToAnyUnitOfWork() }
                .readings(in: .any)
                .willProduce { _ in DeferredTask { [reading] }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            fills.send([reading])
            fills.send(completion: .finished)
            let expected = PressureReport(
                pressure: reading.pressure,
                timestamp: hour,
                threeHourChange: nil,
                unit: .inchesOfMercury
            ).sent(at: hour).applicationContext

            let sut = Container.pressureReportSender()
            await sut.run(after: stored, risks: AsyncStream { $0.finish() })

            verify(session).updateApplicationContext(.value(expected)).called(.once)
        }
    }

    @Test func aReportThatFailedToSendIsSentAgainAtTheNextFill() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any)
                .willProduce { _ in DeferredTask { throw WatchSessionError.contextNotUpdated }.eraseToAnyUnitOfWork() }
                .updateApplicationContext(.any)
                .willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            fills.send([reading])
            fills.send(completion: .finished)

            let sut = Container.pressureReportSender()
            await sut.run(after: stored, risks: AsyncStream { $0.finish() })

            verify(session).updateApplicationContext(.any).called(.exactly(2))
        }
    }

    // No watch paired, its app not installed (counterpartUnavailable), or a device that can't pair
    // one (unsupported): the report isn't recorded as sent, so the same report goes once a watch is
    // there, at the next fill.
    @Test(arguments: [WatchSessionError.counterpartUnavailable, .unsupported])
    func aReportNotSentForLackOfAWatchIsSentAtTheNextFill(noWatch: WatchSessionError) async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any)
                .willProduce { _ in DeferredTask { throw noWatch }.eraseToAnyUnitOfWork() }
                .updateApplicationContext(.any)
                .willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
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
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            fills.send([reading])
            fills.send(completion: .finished)
            let expected = PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                .sent(at: hour).applicationContext

            let sut = Container.pressureReportSender()
            await sut.run(after: stored, risks: AsyncStream { $0.finish() })

            verify(session).updateApplicationContext(.value(expected)).called(.exactly(2))
        }
    }

    // A risk with no level to tell leaves the report as it was, which goes because the first never
    // reached a watch.
    @Test func aReportNotSentForLackOfAWatchIsSentAtTheNextRisk() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any)
                .willProduce { _ in DeferredTask { throw WatchSessionError.counterpartUnavailable }.eraseToAnyUnitOfWork() }
                .updateApplicationContext(.any)
                .willProduce { context in DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork() }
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
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let (risks, risk) = AsyncStream<RiskAssessments<PainKind.Category>>.makeStream()
            let expected = PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                .sent(at: hour).applicationContext

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: risks) }
            risk.yield(.assessed([PainKind.migraine.category: .noRecentWeather]))
            var reports = sent.makeAsyncIterator()
            let actual = await reports.next()
            fills.send(completion: .finished)
            await running.value

            #expect(actual == expected)
        }
    }

    // A pick of the unit already in use leaves the report as it was, which goes because the first
    // never reached a watch.
    @Test func aReportNotSentForLackOfAWatchIsSentAtTheNextPick() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any)
                .willProduce { _ in DeferredTask { throw WatchSessionError.counterpartUnavailable }.eraseToAnyUnitOfWork() }
                .updateApplicationContext(.any)
                .willProduce { context in DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let (picks, pick) = AsyncStream<PressureUnit>.makeStream()
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willReturn(picks)
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let expected = PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                .sent(at: hour).applicationContext

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: AsyncStream { $0.finish() }) }
            pick.yield(.hectopascals)
            var reports = sent.makeAsyncIterator()
            let actual = await reports.next()
            fills.send(completion: .finished)
            await running.value

            #expect(actual == expected)
        }
    }

    // Settings sets the unit through the preference it resolves; no fill need follow.
    @Test func pickingAUnitSendsTheReportInItAtOnce() async throws {
        let suiteName = "PressureReportSenderTests.pick.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.pressureUnitPreference.useProduction()
            Container.pressureUnitDefaults.register { defaults }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let expected = [
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .inchesOfMercury)
                    .sent(at: hour).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour).applicationContext
            ]

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: AsyncStream { $0.finish() }) }
            var reports = sent.makeAsyncIterator()
            let actualFirst = await reports.next()
            Container.pressureUnitPreference().setUnit(.hectopascals)
            let actualSecond = await reports.next()
            fills.send(completion: .finished)
            await running.value

            #expect([actualFirst, actualSecond] == expected)
        }
    }

    // Picks reach the run in order, so a report sent for the repeated pick would come before the
    // hectopascals one.
    @Test func pickingTheUnitAlreadyPickedSendsNoReport() async throws {
        let suiteName = "PressureReportSenderTests.samePick.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.pressureUnitPreference.useProduction()
            Container.pressureUnitDefaults.register { defaults }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let expected = [
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .inchesOfMercury)
                    .sent(at: hour).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour).applicationContext
            ]

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: AsyncStream { $0.finish() }) }
            var reports = sent.makeAsyncIterator()
            let actualFirst = await reports.next()
            Container.pressureUnitPreference().setUnit(.inchesOfMercury)
            Container.pressureUnitPreference().setUnit(.hectopascals)
            let actualSecond = await reports.next()
            fills.send(completion: .finished)
            await running.value

            #expect([actualFirst, actualSecond] == expected)
        }
    }

    // The pick's read shows the run is in the loop that waits for the next fill or pick.
    @Test func aRunWaitingForTheNextFillEndsWhenCancelled() async {
        await withTestContainer {
            Container.pressureReportSender.useProduction()
            let (read, reads) = AsyncStream<Void>.makeStream()
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask {
                    reads.yield()
                    return []
                }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let (picks, pick) = AsyncStream<PressureUnit>.makeStream()
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury)
            given(unit).unitUpdates().willReturn(picks)
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.migraine)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_346_800))
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: AsyncStream { $0.finish() }) }
            var readsMade = read.makeAsyncIterator()
            _ = await readsMade.next()
            pick.yield(.hectopascals)
            _ = await readsMade.next()
            running.cancel()
            await running.value

            verify(history).readings(in: .any).called(.exactly(2))
        }
    }

    // The report goes out at once with no risk, then with each risk's level as it is worked out, and
    // with none again when there's none to tell; a fill after a risk keeps its level.
    @Test func eachRiskWorkedOutSendsTheReportWithItsLevel() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let first = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            let second = PressureReading(
                pressure: Measurement(value: 1_016, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(3_600),
                source: .weather
            )
            try await Container.pressureHistoryStore().append([first]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork()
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
            given(clock).now.willReturn(hour.addingTimeInterval(2 * 3_600))
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let (risks, risk) = AsyncStream<RiskAssessments<PainKind.Category>>.makeStream()
            let expected = [
                PressureReport(pressure: first.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext,
                PressureReport(pressure: first.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals, risk: .high)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext,
                PressureReport(pressure: second.pressure, timestamp: second.timestamp, threeHourChange: nil, unit: .hectopascals, risk: .high)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext,
                PressureReport(pressure: second.pressure, timestamp: second.timestamp, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext
            ]

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: risks) }
            var reports = sent.makeAsyncIterator()
            var actual = [await reports.next()]
            risk.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))]))
            actual.append(await reports.next())
            try await Container.pressureHistoryStore().append([second]).execute()
            fills.send([second])
            actual.append(await reports.next())
            risk.yield(.assessed([PainKind.migraine.category: .noRecentWeather]))
            actual.append(await reports.next())
            fills.send(completion: .finished)
            await running.value

            #expect(actual == expected)
        }
    }

    // Before the model fits there is no risk, so the watch is sent none: a person who removes the
    // fifth migraine after a high risk sees the trend alone on the watch again.
    @Test func noModelYetSendsTheReportWithNoLevel() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork()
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
            given(clock).now.willReturn(hour.addingTimeInterval(2 * 3_600))
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let (risks, risk) = AsyncStream<RiskAssessments<PainKind.Category>>.makeStream()
            let expected = [
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals, risk: .high)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext
            ]

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: risks) }
            var reports = sent.makeAsyncIterator()
            var actual = [await reports.next()]
            risk.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 5
            ))]))
            actual.append(await reports.next())
            risk.yield(.assessed([PainKind.migraine.category: .insufficientData(.migraines(remaining: 1))]))
            actual.append(await reports.next())
            fills.send(completion: .finished)
            await running.value

            #expect(actual == expected)
        }
    }

    // A risk that couldn't be worked out says nothing new: no report goes out for it, so the watch
    // keeps the high level, and the next report is the moderate risk after it. The risks come in one
    // stream, so they are taken in order.
    @Test func aRiskThatCouldNotBeWorkedOutLeavesTheLastLevel() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork()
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
            given(clock).now.willReturn(hour.addingTimeInterval(2 * 3_600))
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let (risks, risk) = AsyncStream<RiskAssessments<PainKind.Category>>.makeStream()
            let expected = [
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals, risk: .high)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals, risk: .moderate)
                    .sent(at: hour.addingTimeInterval(2 * 3_600)).applicationContext
            ]

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: risks) }
            var reports = sent.makeAsyncIterator()
            var actual = [await reports.next()]
            risk.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))]))
            actual.append(await reports.next())
            risk.yield(.unavailable)
            risk.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.6,
                median: 0.6,
                interval: 0.6 ... 0.6,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))]))
            actual.append(await reports.next())
            fills.send(completion: .finished)
            await running.value

            #expect(actual == expected)
        }
    }

    // Each risk reads the history once; the fourth read shows the run has taken every risk, and the
    // fills end after it.
    @Test func aRiskOfTheLevelSentAlreadySendsNothingMore() async {
        await withTestContainer {
            Container.pressureReportSender.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            let (read, reads) = AsyncStream<Void>.makeStream()
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask {
                    reads.yield()
                    return [reading]
                }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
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
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let (risks, risk) = AsyncStream<RiskAssessments<PainKind.Category>>.makeStream()
            let low = RiskAssessments<PainKind.Category>.assessed([
                PainKind.migraine.category: .risk(MigraineRisk(
                    probability: 0.2, median: 0.2, interval: 0.2 ... 0.2, usualProbability: 0.4, migrainesLogged: 6
                ))
            ])
            risk.yield(low)
            risk.yield(low)
            risk.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.25,
                median: 0.25,
                interval: 0.25 ... 0.25,
                usualProbability: 0.4,
                migrainesLogged: 7
            ))]))
            risk.finish()
            let expected = PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals, risk: .low)
                .sent(at: hour).applicationContext

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: risks) }
            var readsMade = read.makeAsyncIterator()
            for _ in 0 ..< 4 {
                _ = await readsMade.next()
            }
            fills.send(completion: .finished)
            await running.value

            verify(session).updateApplicationContext(.value(expected)).called(.once)
            verify(session).updateApplicationContext(.any).called(.exactly(2))
        }
    }

    @Test func pickingAMainKindSendsTheReportWithItAtOnce() async throws {
        let suiteName = "PressureReportSenderTests.kind.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.mainPainKindPreference.useProduction()
            Container.mainPainKindDefaults.register { defaults }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let expected = [
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour).applicationContext,
                PressureReport(
                    pressure: reading.pressure,
                    timestamp: hour,
                    threeHourChange: nil,
                    unit: .hectopascals,
                    mainKind: .jointPain(.knees)
                ).sent(at: hour).applicationContext
            ]

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: AsyncStream { $0.finish() }) }
            var reports = sent.makeAsyncIterator()
            let actualFirst = await reports.next()
            Container.mainPainKindPreference().setKind(.jointPain(.knees))
            let actualSecond = await reports.next()
            fills.send(completion: .finished)
            await running.value

            #expect([actualFirst, actualSecond] == expected)
        }
    }

    // The report carries the main kind's risk: the migraine's high while it is the main kind, and
    // joint pain's low at once when the person picks joint pain in the knees, which joint pain
    // anywhere's model speaks for.
    @Test func pickingAnotherMainKindSendsThatKindsLevel() async throws {
        let suiteName = "PressureReportSenderTests.kindLevel.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.mainPainKindPreference.useProduction()
            Container.mainPainKindDefaults.register { defaults }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let (risks, risk) = AsyncStream<RiskAssessments<PainKind.Category>>.makeStream()
            let expected = [
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals, risk: .high)
                    .sent(at: hour).applicationContext,
                PressureReport(
                    pressure: reading.pressure,
                    timestamp: hour,
                    threeHourChange: nil,
                    unit: .hectopascals,
                    risk: .low,
                    mainKind: .jointPain(.knees)
                ).sent(at: hour).applicationContext
            ]

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: risks) }
            var reports = sent.makeAsyncIterator()
            var actual = [await reports.next()]
            risk.yield(.assessed([
                PainKind.migraine.category: .risk(MigraineRisk(
                    probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 6
                )),
                PainKind.jointPain(.hips).category: .risk(MigraineRisk(
                    probability: 0.1,
                    median: 0.1,
                    interval: 0.1 ... 0.1,
                    usualProbability: 0.4,
                    migrainesLogged: 8
                ))
            ]))
            actual.append(await reports.next())
            Container.mainPainKindPreference().setKind(.jointPain(.knees))
            actual.append(await reports.next())
            fills.send(completion: .finished)
            await running.value

            #expect(actual == expected)
        }
    }

    // The migraine's risk is high, then the log holds no migraine (each removed), so the risks have
    // none of it: the report carries no level.
    @Test func aKindTheRisksNoLongerHoldSendsNoLevel() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            try await Container.pressureHistoryStore().append([reading]).execute()
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork()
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
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let (risks, risk) = AsyncStream<RiskAssessments<PainKind.Category>>.makeStream()
            let expected = [
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals, risk: .high)
                    .sent(at: hour).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour).applicationContext
            ]

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: risks) }
            var reports = sent.makeAsyncIterator()
            var actual = [await reports.next()]
            risk.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                probability: 0.9,
                median: 0.9,
                interval: 0.9 ... 0.9,
                usualProbability: 0.4,
                migrainesLogged: 6
            ))]))
            actual.append(await reports.next())
            risk.yield(.assessed([:]))
            actual.append(await reports.next())
            fills.send(completion: .finished)
            await running.value

            #expect(actual == expected)
        }
    }

    // The migraine is the main kind, so the reports carry its level; headache's is high, then low.
    // Then the risks can't be worked out, and the person picks headache: the report carries
    // headache's last level, low, though it was never the main kind's. Each cause reads the history
    // once; the fourth read shows the run has taken the risks that couldn't be worked out.
    @Test func pickingAnotherMainKindWhileTheRisksCannotBeWorkedOutSendsThatKindsLastLevel() async throws {
        let suiteName = "PressureReportSenderTests.kindLastLevel.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.mainPainKindPreference.useProduction()
            Container.mainPainKindDefaults.register { defaults }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let reading = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            let (read, reads) = AsyncStream<Void>.makeStream()
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask {
                    reads.yield()
                    return [reading]
                }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            let (sent, send) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { context in
                DeferredTask { send.yield(context) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour)
            Container.migraineLogClock.register { clock }
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let (risks, risk) = AsyncStream<RiskAssessments<PainKind.Category>>.makeStream()
            let expected = [
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals)
                    .sent(at: hour).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals, risk: .high)
                    .sent(at: hour).applicationContext,
                PressureReport(pressure: reading.pressure, timestamp: hour, threeHourChange: nil, unit: .hectopascals, risk: .low)
                    .sent(at: hour).applicationContext,
                PressureReport(
                    pressure: reading.pressure,
                    timestamp: hour,
                    threeHourChange: nil,
                    unit: .hectopascals,
                    risk: .low,
                    mainKind: .headache
                ).sent(at: hour).applicationContext
            ]

            let sut = Container.pressureReportSender()
            let running = Task { await sut.run(after: stored, risks: risks) }
            var readsMade = read.makeAsyncIterator()
            _ = await readsMade.next()
            risk.yield(.assessed([
                PainKind.migraine.category: .risk(MigraineRisk(
                    probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 6
                )),
                PainKind.headache.category: .risk(MigraineRisk(
                    probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 6
                ))
            ]))
            _ = await readsMade.next()
            risk.yield(.assessed([
                PainKind.migraine.category: .risk(MigraineRisk(
                    probability: 0.1, median: 0.1, interval: 0.1 ... 0.1, usualProbability: 0.4, migrainesLogged: 6
                )),
                PainKind.headache.category: .risk(MigraineRisk(
                    probability: 0.1, median: 0.1, interval: 0.1 ... 0.1, usualProbability: 0.4, migrainesLogged: 6
                ))
            ]))
            _ = await readsMade.next()
            risk.yield(.unavailable)
            _ = await readsMade.next()
            Container.mainPainKindPreference().setKind(.headache)
            var reports = sent.makeAsyncIterator()
            var actual: [[String: Data]?] = []
            for _ in 0 ..< 4 {
                actual.append(await reports.next())
            }
            fills.send(completion: .finished)
            await running.value

            #expect(actual == expected)
        }
    }
}
