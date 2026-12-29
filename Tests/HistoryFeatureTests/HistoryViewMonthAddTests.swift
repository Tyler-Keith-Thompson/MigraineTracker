import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import PressureHistory
import PressureTimelineModule
import PressureUnits
import SwiftUI
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// See HistoryViewTests.swift for withMainSerialExecutor.
//
// The pressure history is the real one, in memory: 700 hours of the weather, one reading an hour up
// to 2:52 PM UTC on Tuesday, December 15, 2026, so over Month the line's buckets, and so its moments,
// are two hours long, aligned to the reference date: 6:00 to 8:00 PM, and so on. A migraine added at
// one starts at its middle (BackdatedStart). The migraine log is a mock over a list the test holds,
// with one migraine at 3:30 PM, and Health a mock not asked yet. The wall clock is a mock at 3:52 PM.
// The words are in en_US and UTC.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewMonthAddTests {
    @Test func overAMonthTheAddButtonSaysTheMiddleOfItsTwoHourMomentAndAddsThere() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 700).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour % 7), unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                // 6:30 PM on Monday, December 14, in the moment from 6:00 to 8:00 PM, whose middle is 7:00 PM.
                let sixThirtyPM = Date(timeIntervalSince1970: 1_797_273_000)
                let expectedStart = Date(timeIntervalSince1970: 1_797_274_800)
                let expectedBucketWidth: TimeInterval = 7_200
                let expectedButtonWords = "Add a migraine at 7:00\u{202F}PM"
                let expectedAddedWords = "Migraine added at 7:00\u{202F}PM on Dec 14"
                var actualBucketWidth: TimeInterval?
                var actualButtonWords: String?
                var actualButtonLabel: String?
                var actualChartAction: Bool?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.month)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let panels = view.findAll(PressureTimelinePanel.self)
                            let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                            guard try panel.actualView().period == .month else {
                                throw InspectionError.notSupported("Not a month yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        actualBucketWidth = try panel.actualView().timeline.bucketWidth
                        try panel.actualView().scrub(.drag(sixThirtyPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        let button = try view.find(viewWithAccessibilityIdentifier: "addMigraine").button()
                        actualButtonWords = try button.labelView().text().string()
                        actualButtonLabel = try button.accessibilityLabel().string()
                        actualChartAction = (try? view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                            .accessibilityActions().find(button: expectedButtonWords)) != nil
                        try button.tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedAddedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                #expect(actualBucketWidth == expectedBucketWidth)
                #expect(actualButtonWords == expectedButtonWords)
                #expect(actualButtonLabel == expectedButtonWords)
                #expect(actualChartAction == true)
                verify(migraineLog).append(.matching { $0.start == expectedStart }).called(.once)
            }
        }
    }
}
