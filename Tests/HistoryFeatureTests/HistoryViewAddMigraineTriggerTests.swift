import Afluent
import AfluentTesting
import AirQualityHistory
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
@testable import HistoryFeature

// The toggles under the words about a migraine added at a moment. The screen is set up as in
// HistoryViewAddMigraineTests.swift; the mock log changes the triggers of what it holds, so the
// list read again after a save says them.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewAddMigraineTriggerTests {
    @Test func aMigraineAddedAtAMomentOffersTheTogglesUnderTheWordsAndEachSavesOnIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .updateTriggers(of: .any, to: .any).willProduce { entry, triggers in
                        DeferredTask {
                            logged.withLock { $0 = $0.map { $0.id == entry.id ? $0.replacingTriggers(with: triggers) : $0 } }
                        }.eraseToAnyUnitOfWork()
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
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let expectedWords = "Migraine added for Dec 15, 2026 at 2:00\u{202F}PM"
                let expectedDeleteLabel = "Delete the migraine of Tuesday, December 15, 2026 at 2:00\u{202F}PM"
                let expectedLine = "Before it: stress"
                var stressSelected = false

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
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "confirmAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "confirmAddedMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(text: expectedWords)
                            _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == expectedDeleteLabel })
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(viewWithAccessibilityIdentifier: "triggerPicker").find(text: "Anything that came before it?")
                        try view.find(button: "Stress").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: expectedLine)
                            guard try !view.find(button: "Stress").isDisabled() else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        stressSelected = try view.find(button: "Stress").accessibilityTraits().contains(.isSelected)
                    }
                }

                #expect(stressSelected)
                verify(migraineLog)
                    .updateTriggers(of: .matching { $0.start == twoPM }, to: .value(Triggers([.stress])))
                    .called(.once)
            }
        }
    }

    @Test func addingAMigraineWaitsForASaveOfTriggersAndTheListThenShowsThem() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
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
                let earlier = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))
                // The save of the triggers runs until the test lets it end.
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let logged = Mutex([earlier])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .updateTriggers(of: .any, to: .any).willProduce { entry, triggers in
                        DeferredTask {
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            logged.withLock { $0 = $0.map { $0.id == entry.id ? $0.replacingTriggers(with: triggers) : $0 } }
                        }.eraseToAnyUnitOfWork()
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
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let expectedWords = "Migraine added for Dec 15, 2026 at 2:00\u{202F}PM"
                let expectedLine = "Before it: stress"
                var confirmOffWhileSaving = false
                var confirmOnAfter = false
                var pickersAfterAdding = 0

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "editTriggers")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "editTriggers").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Stress") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Stress").tap()
                    }
                    try await saveStarted.execute()
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "confirmAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        confirmOffWhileSaving = try view.find(viewWithAccessibilityIdentifier: "confirmAddedMigraine").button().isDisabled()
                    }
                    try releaseSave.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: expectedLine)
                            guard try !view.find(viewWithAccessibilityIdentifier: "confirmAddedMigraine").button().isDisabled() else {
                                throw CancellationError()
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        confirmOnAfter = try !view.find(viewWithAccessibilityIdentifier: "confirmAddedMigraine").button().isDisabled()
                        try view.find(viewWithAccessibilityIdentifier: "confirmAddedMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: expectedWords)
                            _ = try view.find(viewWithAccessibilityIdentifier: "triggerPicker")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        pickersAfterAdding = view.findAll(ViewType.Text.self, where: { try $0.string() == "Anything that came before it?" }).count
                    }
                }

                #expect(confirmOffWhileSaving)
                #expect(confirmOnAfter)
                #expect(pickersAfterAdding == 1)
                verify(migraineLog)
                    .updateTriggers(of: .value(earlier), to: .value(Triggers([.stress])))
                    .called(.once)
            }
        }
    }
}
