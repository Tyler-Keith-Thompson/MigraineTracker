// ViewInspector hosts views on watchOS through the host app's root view (tools/watchos:test_host),
// which only the watch simulator has: these run there alone (HOSTED_SIMULATOR_TESTS).
#if os(watchOS)
import Afluent
import AfluentTesting
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WatchTransfer
@testable import WatchHomeFeature

// The legend, opened from the watch's screen with its services real over a mocked watch session, as
// WatchHomeViewTests runs it. 2026-12-15T15:00Z is 1_797_346_800.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)), .hostedViewsGone)
struct WatchLegendViewTests {
    @Test func theButtonOpensTheLegendInTheReportsUnitAndLogsNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let report = PressureReport(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    threeHourChange: Measurement(value: -2.44, unit: .hectopascals),
                    unit: .hectopascals,
                    risk: .high
                )
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                let (contexts, context) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).receivedApplicationContext.willReturn(contexts)
                given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                Container.watchSession.register { session }
                Container.pressureReportReceiver.useProduction()
                Container.barometerRecorder.useProduction()
                Container.migraineSender.useProduction()
                Container.recentEntries.useProduction()
                Container.migraineLogStore.useProduction()
                Container.watchTransferClock.register { AnyClock(TestClock()) }
                let clock = MockWallClock()
                given(clock).now.willReturn(hour)
                Container.migraineLogClock.register { clock }
                Container.announcementService.useProduction()
                let receiver = Container.pressureReportReceiver()
                let receiving = Task { await receiver.run() }
                let expectedTitle = "Pressure falling fast"
                let expectedLegend = WatchLegend(unit: .hectopascals, locale: Locale(identifier: "en_US"))
                let sut = WatchHomeView()
                let inspection = sut.inspection
                var openedBeforeTheTap: Bool?
                var actualLegend: WatchLegend?

                try await ViewHosting.host(
                    sut
                        .environment(\.scenePhase, .active)
                        .environment(\.locale, Locale(identifier: "en_US"))
                ) {
                    context.yield(report.applicationContext)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        openedBeforeTheTap = (try? view.find(WatchLegendView.self)) != nil
                        try view.find(button: "What the symbols mean").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualLegend = try view.find(WatchLegendView.self).actualView().legend
                    }
                }
                context.finish()
                await receiving.value
                let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(openedBeforeTheTap == false)
                #expect(actualLegend == expectedLegend)
                #expect(kept.isEmpty)
                verify(session).transferUserInfo(.any).called(.never)
            }
        }
    }

    @Test func everyRowShowsItsSymbolAndItsWordsAndReadsAsOneSentence() throws {
        let legend = WatchLegend(unit: .inchesOfMercury, locale: Locale(identifier: "en_US"))
        let rows = legend.pressure.rows + legend.risk.rows + legend.others
        let expectedLabels = rows.map(\.accessibilityLabel)
        let expectedSymbols = rows.compactMap(\.mark.symbolName)
        let expectedTexts = [legend.pressure.title] + legend.pressure.rows.flatMap { [$0.title, $0.detail].compactMap(\.self) }
            + [legend.risk.title] + legend.risk.rows.flatMap { [$0.title, $0.detail].compactMap(\.self) }
            + ["The weather is over 3 hours old", "--", "Nothing from your iPhone yet"]
        let sut = WatchLegendView(legend: legend)

        let actualLabels = try expectedLabels.map { label in
            try sut.inspect().find(viewWithAccessibilityLabel: label).accessibilityLabel().string()
        }
        let actualSymbols = try sut.inspect().findAll(ViewType.Image.self).map { try $0.actualImage().name() }
        let actualTexts = try sut.inspect().findAll(ViewType.Text.self).map { try $0.string() }

        #expect(actualLabels == expectedLabels)
        #expect(actualSymbols == expectedSymbols)
        #expect(actualTexts == expectedTexts)
    }

    // In the legend's order: rising, steady, falling, falling fast; low, moderate, high; then the clock
    // and the "--", in the color of plain words. The color is on the group around each mark.
    @Test func everyMarkIsInTheColorTheScreenDrawsItIn() throws {
        let expected: [Color] = [
            .watchFront, .watchFront, .watchAmber, .watchSignal,
            .watchFront, .watchAmber, .watchSignal,
            .primary, .primary
        ]
        let sut = WatchLegendView(legend: WatchLegend(unit: .inchesOfMercury, locale: Locale(identifier: "en_US")))

        let actual = try sut.inspect().findAll(ViewType.Group.self).compactMap { try? $0.foregroundStyleShapeStyle(Color.self) }

        #expect(actual == expected)
    }
}
#endif
