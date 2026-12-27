import Afluent
import DependencyInjection
import Foundation
import IntentSupport
import MigraineLog
import Mockable
import PressureUnits
import Testing
import WatchTransfer
@testable import WatchSiriIntents

// The report was for 2026-12-16 15:00 UTC, 1_797_433_200.
@Suite(.timeLimit(.minutes(1)))
struct PressureAnswerTests {
    @Test(arguments: [
        (PressureUnit.inchesOfMercury, 0.0, "The pressure is 29.92 inches of mercury and falling, down 0.05 inches of mercury in 3 hours."),
        (.hectopascals, 10_800, "The pressure is 1013 hectopascals and falling, down 1.7 hectopascals in 3 hours."),
        (
            .hectopascals, 10_801,
            "The newest weather is 3 hours old. The pressure was 1013 hectopascals and falling, down 1.7 hectopascals in 3 hours."
        )
    ])
    func theReportsPressureIsSaidInItsUnitWithItsAgeOnceOld(unit: PressureUnit, age: TimeInterval, expected: String) async throws {
        try await withTestContainer {
            let timestamp = Date(timeIntervalSince1970: 1_797_433_200)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(timestamp.addingTimeInterval(age))
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.pressureAnswer.useProduction()
            try await Container.pressureReportStore().keep(PressureReport(
                pressure: Measurement(value: 1_013.25, unit: .hectopascals),
                timestamp: timestamp,
                threeHourChange: Measurement(value: -1.7, unit: .hectopascals),
                unit: unit
            )).execute()

            let actual = try await Container.pressureAnswer().sentence(locale: Locale(identifier: "en_US"))

            #expect(actual == expected)
        }
    }

    @Test func withNoReportItSaysTheIPhoneHasSentNone() async throws {
        try await withTestContainer {
            Container.migraineLogClock.register { MockWallClock() }
            Container.pressureReportStore.useProduction()
            Container.pressureAnswer.useProduction()

            let actual = try await Container.pressureAnswer().sentence(locale: Locale(identifier: "en_US"))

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
            Container.pressureAnswer.useProduction()

            let actual = try await Container.pressureAnswer().sentence(locale: Locale(identifier: "en_US"))

            #expect(actual == "Headfront can't read what your iPhone sent right now. If your watch has just restarted, unlock it once and ask again.")
        }
    }

    // The answers and the watch's screen must call the same weather old.
    @Test func theAnswersGiveTheAgeFromWhenTheScreenDoes() {
        #expect(WeatherAge.staleAge == PressureReport.staleAge)
    }
}
