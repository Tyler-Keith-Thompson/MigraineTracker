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
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// Entries of every kind in the history: the list names each one's kind, its Delete button says it to
// VoiceOver, and the callout names the kinds that started in the moment selected. The log and the
// pressure history are the real ones, in memory; the unit, the clock and Health mocks. See
// HistoryViewTests.swift for withMainSerialExecutor and the waits.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewPainKindTests {
    @Test func eachEntryShowsItsKindAndItsDeleteButtonSaysIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogStore.useProduction()
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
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
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.announcementService.useProduction()
                let entries = [
                    MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .jointPain(.knees)),
                    MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920), kind: .other(name: try PainName("Sinus pain"))),
                    MigraineEntry(start: Date(timeIntervalSince1970: 1_797_158_520), kind: .headache)
                ]
                for entry in entries {
                    try await Container.migraineLogStore().append(entry).execute()
                }
                let expectedKinds = ["Joint pain in the knees", "Sinus pain", "Headache"]
                let expectedLabels = [
                    "Delete the joint pain in the knees of Tuesday, December 15, 2026 at 3:42\u{202F}PM",
                    "Delete the Sinus pain of Monday, December 14, 2026 at 3:42\u{202F}PM",
                    "Delete the headache of Sunday, December 13, 2026 at 10:42\u{202F}AM"
                ]
                var actualKinds: [String] = []
                var actualLabels: [String] = []

                let sut = HistoryView()
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(button: "Delete")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualKinds = expectedKinds.filter { (try? view.find(text: $0)) != nil }
                        actualLabels = try view
                            .findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }

                #expect(actualKinds == expectedKinds)
                #expect(actualLabels == expectedLabels)
            }
        }
    }

    // The entries that start in the hour from 3:00 PM, the moment the drag selects, the callout's
    // line for each kind, each after its kind's symbol, hidden from VoiceOver, which hears them as the
    // one sentence that ends the chart's value.
    @Test(arguments: zip(
        [
            [(1_797_348_600, PainKind.jointPain(nil))],
            [(1_797_348_600, .backPain), (1_797_349_200, .backPain)],
            [(1_797_347_400, .migraine), (1_797_348_600, .headache), (1_797_349_200, .migraine)]
        ] as [[(TimeInterval, PainKind)]],
        [
            (["Joint pain started at 3:30\u{202F}PM"], "Joint pain started at 3:30\u{202F}PM"),
            (["2 episodes of back pain started"], "2 episodes of back pain started"),
            (["2 migraines started", "1 headache started"], "2 migraines and 1 headache started")
        ] as [([String], String)]
    ))
    func theCalloutNamesTheKindsThatStartedInTheMoment(starts: [(TimeInterval, PainKind)], expected: ([String], String)) async throws {
        let (expectedLines, expectedLabel) = expected
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                // Six hours of the weather, which make the moments hours, and the barometer's last
                // half hour.
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                let barometer = (1 ... 30).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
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
                Container.migraineLogStore.useProduction()
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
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
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                for (start, kind) in starts {
                    try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: start), kind: kind)).execute()
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                var actual: [String] = []
                var actualLabel: String?
                var actualHidden: Bool?
                var actualSymbols: Int?

                let sut = HistoryView()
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
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .barometer })
                        try panel.actualView().scrub(.drag(threePM.addingTimeInterval(2_000)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        let started = try view.find(viewWithAccessibilityIdentifier: "momentStarted")
                        actual = try started.findAll(ViewType.Text.self).map { try $0.string() }
                        actualHidden = try started.accessibilityHidden()
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "barometerTimeline").accessibilityValue().string()
                        actualSymbols = started.findAll(PainMarkSymbol.self).count
                    }
                }

                #expect(actual == expectedLines)
                #expect(actualLabel?.hasSuffix("\(expectedLabel).") == true)
                #expect(actualHidden == true)
                #expect(actualSymbols == expectedLines.count)
            }
        }
    }
}
