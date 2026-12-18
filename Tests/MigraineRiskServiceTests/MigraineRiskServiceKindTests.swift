import Afluent
import BarometerService
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import PressureHistory
import Testing
@testable import MigraineRiskService

// The risk service against the real history, migraine log and model store, kept in memory, with the
// wall clock and the notifications mocked: the model learns from migraines alone, so other kinds of
// pain in the log count for nothing. Times count from 2026-12-16 00:00 UTC.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceKindTests {
    // Four migraines and four entries of other kinds: eight in the log, but one migraine short of a
    // model, and the model kept says four were logged.
    @Test func entriesOfOtherKindsDoNotCountAsMigraines() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather)
            ]).execute()
            let others: [PainKind] = [.headache, .jointPain(.knees), .backPain, .other(name: try PainName("Jaw"))]
            for day in 0 ..< 4 {
                let start = midnight.addingTimeInterval(Double(day - 10) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: start.addingTimeInterval(3_600), kind: others[day])).execute()
            }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessment.insufficientData(.migraines(remaining: 1))
            let expectedLogged = 4

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()
            let actualLogged = try await Container.migraineModelStore().model().execute()?.migrainesLogged

            #expect(actual == expected)
            #expect(actualLogged == expectedLogged)
        }
    }
}
