import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Testing
import WatchTransfer
import WidgetKit
@testable import PressureWidgetFeature

// The log button's timelines, from what the two stores hold: the real ones in memory, or a mock where a
// test makes one fail. Every timeline starts at 2026-12-15T15:00Z, 1_797_346_800.
@Suite(.timeLimit(.minutes(1)))
struct LogPainProviderTests {
    @Test func withNothingKeptYetTheButtonLogsAMigraine() async {
        await withTestContainer {
            Container.pressureReportStore.useProduction()
            Container.recentLogStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let expectedEntries = [LogPainEntry(date: now, face: .button(.migraine, wasUnsaved: false))]
            let expectedPolicy = TimelineReloadPolicy.never

            let actual = await LogPainProvider().timeline(at: now)

            #expect(actual.entries == expectedEntries)
            #expect(actual.policy == expectedPolicy)
        }
    }

    // An entry exactly two hours old still counts as repeated, so the button is back a second later.
    @Test func anEntryLoggedShowsInTheButtonsPlaceUntilItIsOverTwoHoursOld() async throws {
        try await withTestContainer {
            Container.pressureReportStore.useProduction()
            Container.recentLogStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.pressureReportStore().keep(PressureReport(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: now,
                threeHourChange: nil,
                unit: .hectopascals,
                mainKind: .headache
            )).execute()
            let entry = MigraineEntry(start: now.addingTimeInterval(-600), kind: .headache)
            let other = MigraineEntry(start: now, kind: .migraine)
            try await Container.recentLogStore().keep(RecentLog(entries: [entry, other])).execute()
            let expectedEntries = [
                LogPainEntry(date: now, face: .logged(entry)),
                LogPainEntry(date: now.addingTimeInterval(7_200 - 600 + 1), face: .button(.headache, wasUnsaved: false))
            ]
            let expectedPolicy = TimelineReloadPolicy.never

            let actual = await LogPainProvider().timeline(at: now)

            #expect(actual.entries == expectedEntries)
            #expect(actual.policy == expectedPolicy)
        }
    }

    @Test func anEntryThatWasntSavedShowsOverTheButtonForTwoHours() async throws {
        try await withTestContainer {
            Container.pressureReportStore.useProduction()
            Container.recentLogStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.recentLogStore().keep(RecentLog(unsaved: MigraineEntry(start: now))).execute()
            let expected = [
                LogPainEntry(date: now, face: .button(.migraine, wasUnsaved: true)),
                LogPainEntry(date: now.addingTimeInterval(7_201), face: .button(.migraine, wasUnsaved: false))
            ]

            let actual = await LogPainProvider().timeline(at: now)

            #expect(actual.entries == expected)
        }
    }

    @Test func anEntryTooOldToShowIsPassedOver() async throws {
        try await withTestContainer {
            Container.pressureReportStore.useProduction()
            Container.recentLogStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            try await Container.recentLogStore().keep(RecentLog(entries: [MigraineEntry(start: now.addingTimeInterval(-7_201))])).execute()
            let expected = [LogPainEntry(date: now, face: .button(.migraine, wasUnsaved: false))]

            let actual = await LogPainProvider().timeline(at: now)

            #expect(actual.entries == expected)
        }
    }

    // A button that named a migraine could log the wrong kind.
    @Test func aReportThatCantBeReadShowsNoButtonAndIsReadAgain() async {
        await withTestContainer {
            let reports = MockPressureReportStore()
            given(reports).newest().willProduce { DeferredTask { throw PressureReportStoreError.cannotRead }.eraseToAnyUnitOfWork() }
            Container.pressureReportStore.register { reports }
            Container.recentLogStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let expectedEntries = [LogPainEntry(date: now, face: .unreadable)]
            let expectedPolicy = TimelineReloadPolicy.after(now.addingTimeInterval(900))

            let actual = await LogPainProvider().timeline(at: now)

            #expect(actual.entries == expectedEntries)
            #expect(actual.policy == expectedPolicy)
        }
    }

    // A tap then still looks for a repeat, in the app.
    @Test func aRecordThatCantBeReadShowsTheButtonAndIsReadAgain() async {
        await withTestContainer {
            Container.pressureReportStore.useProduction()
            let logs = MockRecentLogStore()
            given(logs).newest().willProduce { DeferredTask { throw RecentLogStoreError.cannotRead }.eraseToAnyUnitOfWork() }
            Container.recentLogStore.register { logs }
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let expectedEntries = [LogPainEntry(date: now, face: .button(.migraine, wasUnsaved: false))]
            let expectedPolicy = TimelineReloadPolicy.after(now.addingTimeInterval(900))

            let actual = await LogPainProvider().timeline(at: now)

            #expect(actual.entries == expectedEntries)
            #expect(actual.policy == expectedPolicy)
        }
    }
}
