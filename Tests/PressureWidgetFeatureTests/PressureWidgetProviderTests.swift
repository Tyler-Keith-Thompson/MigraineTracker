import Afluent
import DependencyInjection
import Foundation
import MigrainePrediction
import Mockable
import Testing
import WatchTransfer
import WidgetKit
@testable import PressureWidgetFeature

// The complications' timelines, from the report the store holds. The store is the real one in memory,
// or a mock where a test makes it fail. Every timeline starts at 2026-12-15T15:00Z, 1_797_346_800.
@Suite(.timeLimit(.minutes(1)))
struct PressureWidgetProviderTests {
    @Test func withNoReportTheTimelineIsOnePlaceholderUntilTheWatchKeepsOne() async {
        await withTestContainer {
            Container.pressureReportStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let expectedEntries = [PressureWidgetEntry(date: now, report: nil)]
            let expectedPolicy = TimelineReloadPolicy.never

            let sut = PressureWidgetProvider()
            let actual = await sut.timeline(at: now)

            #expect(actual.entries == expectedEntries)
            #expect(actual.policy == expectedPolicy)
        }
    }

    @Test func aFreshReportShowsNowAndAgainOnceItIsOld() async throws {
        try await withTestContainer {
            Container.pressureReportStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let report = PressureReport(
                pressure: Measurement(value: 1_008, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3_600),
                threeHourChange: Measurement(value: -2.4, unit: .hectopascals),
                unit: .hectopascals,
                risk: .high
            )
            try await Container.pressureReportStore().keep(report).execute()
            // Two hours and a second after now, the report is three hours and a second old.
            let expectedEntries = [
                PressureWidgetEntry(date: now, report: report),
                PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800 + 2 * 3_600 + 1), report: report)
            ]
            let expectedPolicy = TimelineReloadPolicy.after(Date(timeIntervalSince1970: 1_797_346_800 + 3_600))

            let sut = PressureWidgetProvider()
            let actual = await sut.timeline(at: now)

            #expect(actual.entries == expectedEntries)
            #expect(actual.policy == expectedPolicy)
        }
    }

    @Test func anOldReportShowsNowAloneAndReloadsInAnHour() async throws {
        try await withTestContainer {
            Container.pressureReportStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let report = PressureReport(
                pressure: Measurement(value: 1_008, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 5 * 3_600),
                threeHourChange: nil,
                unit: .hectopascals
            )
            try await Container.pressureReportStore().keep(report).execute()
            let expectedEntries = [PressureWidgetEntry(date: now, report: report)]
            let expectedPolicy = TimelineReloadPolicy.after(Date(timeIntervalSince1970: 1_797_346_800 + 3_600))

            let sut = PressureWidgetProvider()
            let actual = await sut.timeline(at: now)

            #expect(actual.entries == expectedEntries)
            #expect(actual.policy == expectedPolicy)
        }
    }

    @Test func aReportExactlyThreeHoursOldGetsItsSecondEntryASecondLater() async throws {
        try await withTestContainer {
            Container.pressureReportStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let report = PressureReport(
                pressure: Measurement(value: 1_008, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 3 * 3_600),
                threeHourChange: nil,
                unit: .hectopascals
            )
            try await Container.pressureReportStore().keep(report).execute()
            let expectedDates = [now, Date(timeIntervalSince1970: 1_797_346_800 + 1)]

            let sut = PressureWidgetProvider()
            let actual = await sut.timeline(at: now)

            #expect(actual.entries.map(\.date) == expectedDates)
            #expect(actual.entries.map(\.isStale) == [false, true])
        }
    }

    @Test func aStoreThatCantBeReadShowsThePlaceholderAndReadsAgainInFifteenMinutes() async {
        await withTestContainer {
            let store = MockPressureReportStore()
            given(store).newest().willProduce {
                DeferredTask<PressureReport?> { throw PressureReportStoreError.cannotRead }.eraseToAnyUnitOfWork()
            }
            Container.pressureReportStore.register { store }
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let expectedEntries = [PressureWidgetEntry(date: now, report: nil)]
            let expectedPolicy = TimelineReloadPolicy.after(Date(timeIntervalSince1970: 1_797_346_800 + 15 * 60))

            let sut = PressureWidgetProvider()
            let actual = await sut.timeline(at: now)

            #expect(actual.entries == expectedEntries)
            #expect(actual.policy == expectedPolicy)
        }
    }

    @Test func anUnreadableStoreGivesThePlaceholderUntilFifteenMinutesOn() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let expectedEntries = [PressureWidgetEntry(date: now, report: nil)]
        let expectedPolicy = TimelineReloadPolicy.after(Date(timeIntervalSince1970: 1_797_346_800 + 900))

        let actual = PressureWidgetProvider.timeline(for: .unreadable, at: now)

        #expect(actual.entries == expectedEntries)
        #expect(actual.policy == expectedPolicy)
    }

    @Test func noReportYetGivesThePlaceholderUntilTheWatchAppAsksAgain() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let expectedEntries = [PressureWidgetEntry(date: now, report: nil)]
        let expectedPolicy = TimelineReloadPolicy.never

        let actual = PressureWidgetProvider.timeline(for: .none, at: now)

        #expect(actual.entries == expectedEntries)
        #expect(actual.policy == expectedPolicy)
    }

    @Test func aReportGivesItsEntriesAndAReloadInAnHour() {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800 - 4 * 3_600),
            threeHourChange: nil,
            unit: .hectopascals
        )
        let expectedEntries = [PressureWidgetEntry(date: now, report: report)]
        let expectedPolicy = TimelineReloadPolicy.after(Date(timeIntervalSince1970: 1_797_346_800 + 3_600))

        let actual = PressureWidgetProvider.timeline(for: .report(report), at: now)

        #expect(actual.entries == expectedEntries)
        #expect(actual.policy == expectedPolicy)
    }

    // The score alone travels as an argument: TimelineEntryRelevance isn't Sendable.
    @Test(arguments: [(RiskLevel?.some(.high), Float?.some(1)), (.moderate, 0.5), (.low, nil), (nil, nil)])
    func theSmartStackRaisesTheWidgetAsTheRiskRises(risk: RiskLevel?, expectedScore: Float?) {
        let report = PressureReport(
            pressure: Measurement(value: 1_008, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_346_800),
            threeHourChange: nil,
            unit: .hectopascals,
            risk: risk
        )
        let expected = expectedScore.map { TimelineEntryRelevance(score: $0) }
        let sut = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: report)

        let actual = sut.relevance

        #expect(actual == expected)
    }

    @Test func thePlaceholderMakesNoClaimOnTheSmartStack() {
        let sut = PressureWidgetEntry(date: Date(timeIntervalSince1970: 1_797_346_800), report: nil)

        let actual = sut.relevance

        #expect(actual == nil)
    }
}
