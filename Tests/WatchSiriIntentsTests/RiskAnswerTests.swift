import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import Testing
import WatchTransfer
@testable import WatchSiriIntents

// The report was for 2026-12-16 15:00 UTC, 1_797_433_200.
@Suite(.timeLimit(.minutes(1)))
struct RiskAnswerTests {
    @Test(arguments: [
        (RiskLevel.high, PainKind.migraine, 0.0, "High migraine risk for the next 24 hours."),
        (.moderate, .jointPain(nil), 10_800, "Moderate joint pain risk for the next 24 hours."),
        (.low, .headache, 10_801, "The newest weather is 3 hours old. Low headache risk for the 24 hours after that.")
    ])
    func theMainKindsLevelIsSaidWithTheWeathersAgeOnceOld(
        risk: RiskLevel, kind: PainKind, age: TimeInterval, expected: String
    ) async throws {
        try await withTestContainer {
            let timestamp = Date(timeIntervalSince1970: 1_797_433_200)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(timestamp.addingTimeInterval(age))
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.riskAnswer.useProduction()
            try await Container.pressureReportStore().keep(PressureReport(
                pressure: Measurement(value: 1_013.25, unit: .hectopascals),
                timestamp: timestamp,
                threeHourChange: nil,
                unit: .hectopascals,
                risk: risk,
                mainKind: kind
            )).execute()

            let actual = try await Container.riskAnswer().sentence()

            #expect(actual == expected)
        }
    }

    @Test func aReportWithoutARiskSaysThereIsNoneYet() async throws {
        try await withTestContainer {
            Container.migraineLogClock.register { MockWallClock() }
            Container.pressureReportStore.useProduction()
            Container.riskAnswer.useProduction()
            try await Container.pressureReportStore().keep(PressureReport(
                pressure: Measurement(value: 1_013.25, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_433_200),
                threeHourChange: nil,
                unit: .hectopascals,
                mainKind: .headache
            )).execute()

            let actual = try await Container.riskAnswer().sentence()

            #expect(actual == "There's no headache risk to tell yet. Headfront on your iPhone says what it still needs.")
        }
    }

    @Test func withNoReportItSaysTheIPhoneHasSentNone() async throws {
        try await withTestContainer {
            Container.migraineLogClock.register { MockWallClock() }
            Container.pressureReportStore.useProduction()
            Container.riskAnswer.useProduction()

            let actual = try await Container.riskAnswer().sentence()

            #expect(actual == "Your iPhone hasn't sent the weather to your watch yet. Open Headfront on your iPhone, then ask again.")
        }
    }

    // As before the watch is first unlocked after it starts.
    @Test func aReportThatCannotBeReadIsSaidSo() async throws {
        try await withTestContainer {
            Container.migraineLogClock.register { MockWallClock() }
            let reports = MockPressureReportStore()
            given(reports).newest().willProduce { DeferredTask { throw PressureReportStoreError.cannotRead }.eraseToAnyUnitOfWork() }
            Container.pressureReportStore.register { reports }
            Container.riskAnswer.useProduction()

            let actual = try await Container.riskAnswer().sentence()

            #expect(actual == "Headfront can't read what your iPhone sent right now. If your watch has just restarted, unlock it once and ask again.")
        }
    }
}
