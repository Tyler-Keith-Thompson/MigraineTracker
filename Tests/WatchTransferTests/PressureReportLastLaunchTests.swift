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

// The level a report carries before this launch has worked out the main kind's risk: the one in the last
// context an earlier launch sent, against the real history with one reading, 1018 hPa at 15:00.
@Suite(.timeLimit(.minutes(1)))
struct PressureReportLastLaunchTests {
    // The request that asks for the report may have just launched the app: a report without a level would
    // take the one the watch holds off its screen and face.
    @Test func beforeTheFirstRiskTheReportCarriesTheLevelSentLast() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let last = PressureReport(
                pressure: Measurement(value: 1_020, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(-3_600),
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .high,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(-3_600)
            )
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { last.applicationContext }.eraseToAnyUnitOfWork() }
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
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let expected = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .high,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(600)
            )

            let sut = Container.pressureReportSender()
            let actual = try await sut.newestReport().execute()

            #expect(actual == expected)
            verify(session).updateApplicationContext(.value(expected.applicationContext)).called(.once)
        }
    }

    @Test func theLevelSentLastForAnotherMainKindIsNotCarried() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let last = PressureReport(
                pressure: Measurement(value: 1_020, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(-3_600),
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .high,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(-3_600)
            )
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { last.applicationContext }.eraseToAnyUnitOfWork() }
            given(session).remainingComplicationTransfers().willProduce { DeferredTask { 0 }.eraseToAnyUnitOfWork() }
            given(session).updateApplicationContext(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            given(unit).unitUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.pressureUnitPreference.register { unit }
            let kind = MockMainPainKindPreference()
            given(kind).kind.willReturn(.headache)
            given(kind).kindUpdates().willProduce { AsyncStream { $0.finish() } }
            Container.mainPainKindPreference.register { kind }
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let expected = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                risk: nil,
                mainKind: .headache,
                sentAt: hour.addingTimeInterval(600)
            )

            let sut = Container.pressureReportSender()
            let actual = try await sut.newestReport().execute()

            #expect(actual == expected)
        }
    }

    // The log could not be read, or the history could not for the main kind.
    @Test(arguments: [RiskAssessments<PainKind.Category>.unavailable, .assessed([PainKind.migraine.category: .unavailable])])
    func aFirstRiskThatCannotBeWorkedOutKeepsTheLevelSentLast(risks: RiskAssessments<PainKind.Category>) async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let last = PressureReport(
                pressure: Measurement(value: 1_020, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(-3_600),
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .high,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(-3_600)
            )
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { last.applicationContext }.eraseToAnyUnitOfWork() }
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
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let expected = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .high,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(600)
            )

            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { risks }.eraseToAnyUnitOfWork()).execute()

            verify(session).updateApplicationContext(.value(expected.applicationContext)).called(.once)
            verify(session).updateApplicationContext(.any).called(.once)
        }
    }

    // No recent weather, or no entry of the kind left in the log.
    @Test(arguments: [RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .noRecentWeather]), .assessed([:])])
    func aFirstRiskWithNoneToTellClearsTheLevelSentLast(risks: RiskAssessments<PainKind.Category>) async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let last = PressureReport(
                pressure: Measurement(value: 1_020, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(-3_600),
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .high,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(-3_600)
            )
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { last.applicationContext }.eraseToAnyUnitOfWork() }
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
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let expected = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                risk: nil,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(600)
            )

            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { risks }.eraseToAnyUnitOfWork()).execute()

            verify(session).updateApplicationContext(.value(expected.applicationContext)).called(.once)
            verify(session).updateApplicationContext(.any).called(.once)
        }
    }

    @Test func aRiskWithNoneToTellStaysClearedOnceALaterOneCannotBeWorkedOut() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let last = PressureReport(
                pressure: Measurement(value: 1_020, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(-3_600),
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .high,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(-3_600)
            )
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { last.applicationContext }.eraseToAnyUnitOfWork() }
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
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let none = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .noRecentWeather])

            let sut = Container.pressureReportSender()
            try await sut.send(after: DeferredTask { none }.eraseToAnyUnitOfWork()).execute()
            try await sut.send(after: DeferredTask { .unavailable }.eraseToAnyUnitOfWork()).execute()
            let actual = try await sut.newestReport().execute()

            #expect(actual?.risk == nil)
            verify(session).updateApplicationContext(.any).called(.once)
        }
    }

    // Nothing is sent, as it could take the level off the watch.
    @Test(arguments: [WatchSessionError.unsupported, .counterpartUnavailable, .notActivated])
    func aSessionThatCannotSayWhatItSentLastStillGivesAReport(failure: WatchSessionError) async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let session = MockWatchSession()
            given(session).sentApplicationContext().willProduce { DeferredTask { throw failure }.eraseToAnyUnitOfWork() }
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
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                risk: nil,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(600)
            )

            let sut = Container.pressureReportSender()
            let actual = try await sut.newestReport().execute()

            #expect(actual == expected)
            verify(session).updateApplicationContext(.any).called(.never)
        }
    }

    @Test func whatWasSentLastIsReadAgainAfterItCouldNotBe() async throws {
        try await withTestContainer {
            Container.pressureReportSender.useProduction()
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
            ]).execute()
            let last = PressureReport(
                pressure: Measurement(value: 1_020, unit: .hectopascals),
                timestamp: hour.addingTimeInterval(-3_600),
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .high,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(-3_600)
            )
            let session = MockWatchSession()
            given(session).sentApplicationContext()
                .willProduce { DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork() }
                .sentApplicationContext()
                .willProduce { DeferredTask { last.applicationContext }.eraseToAnyUnitOfWork() }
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
            given(clock).now.willReturn(hour.addingTimeInterval(600))
            Container.migraineLogClock.register { clock }
            let expected = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: hour,
                threeHourChange: nil,
                unit: .hectopascals,
                risk: .high,
                mainKind: .migraine,
                sentAt: hour.addingTimeInterval(600)
            )

            let sut = Container.pressureReportSender()
            _ = try await sut.newestReport().execute()
            let actual = try await sut.newestReport().execute()

            #expect(actual == expected)
            verify(session).updateApplicationContext(.value(expected.applicationContext)).called(.once)
        }
    }
}
