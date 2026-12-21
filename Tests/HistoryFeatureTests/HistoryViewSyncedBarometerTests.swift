import Afluent
import AfluentTesting
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import DesignSystem
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import PressureHistory
import PressureTimelineModule
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HistoryFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The pressure history is the real one, in memory, holding two hours of the weather's pressure and
// half an hour of the barometer's, as an iPad holds the readings synced from the person's iPhone or
// its own barometer records. The device's name is the environment's, which the app's root sets.
// The wall clock is a mock at Tuesday, December 15, 2026, 3:52 PM UTC. The screen reads the history
// after it appears, so the test inspects until the barometer's line shows.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewSyncedBarometerTests {
    @Test(arguments: [
        (true, "iPhone", "Your phone's barometer", "Phone barometer pressure"),
        (true, "iPad", "Your iPad's barometer", "iPad barometer pressure"),
        (false, "iPad", "Barometer, from your iPhone", "Barometer pressure from your iPhone")
    ])
    func theBarometersLineReadoutAndHistogramNameTheDeviceItIsOnOrTheIPhoneOnADeviceWithNoBarometer(
        isAvailable: Bool,
        deviceName: String,
        expectedTitle: String,
        expectedSpokenName: String
    ) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let readings = [
                    PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: now - 7_200, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: now - 3_600, source: .weather)
                ] + (1 ... 30).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 840, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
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
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(isAvailable)
                Container.barometerService.register { barometerService }
                try await Container.pressureHistoryStore().append(readings).execute()
                let expectedTimelineTitle = "\(expectedTitle), over time"
                let expectedChartLabel = "\(expectedSpokenName) over time, past week"
                let expectedHistogramLabel = "\(expectedSpokenName), past week"
                // What VoiceOver says of the barometer in a moment selected among its readings.
                let expectedSpokenReading = "\(expectedSpokenName) 840 hectopascals"
                var actualTimelineTitle: String?
                var actualHistogramTitle: String?
                var actualReadoutTitle: String?
                var actualChartLabel: String?
                var actualHistogramLabel: String?
                var actualSpokenMoment: String?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.deviceName, deviceName)
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTimelineTitle = try view.find(text: expectedTimelineTitle).string()
                        let histogram = try view.find(PressureHistogramPanel.self) { try $0.actualView().histogram.source == .barometer }
                        actualHistogramTitle = try histogram.find(text: expectedTitle).string()
                        actualReadoutTitle = try view.find(MomentReadout.self).find(text: expectedTitle).string()
                        actualChartLabel = try view.find(viewWithAccessibilityIdentifier: "barometerTimeline").accessibilityLabel().string()
                        actualHistogramLabel = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram").accessibilityLabel().string()
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .barometer })
                        try panel.actualView().scrub(.drag(now.addingTimeInterval(-600)))
                    }
                    try await sut.inspection.inspect { view in
                        actualSpokenMoment = try view.find(viewWithAccessibilityIdentifier: "barometerTimeline").accessibilityValue().string()
                    }
                }

                #expect(actualTimelineTitle == expectedTimelineTitle)
                #expect(actualHistogramTitle == expectedTitle)
                #expect(actualReadoutTitle == expectedTitle)
                #expect(actualChartLabel == expectedChartLabel)
                #expect(actualHistogramLabel == expectedHistogramLabel)
                #expect(actualSpokenMoment?.contains(expectedSpokenReading) == true)
            }
        }
    }

    // An iPad whose hardware has a barometer: the real barometer service treats it as having none,
    // so the history's barometer line is the iPhone's alone, synced, steady at 1013 hPa, never
    // jumping to the iPad's 1000 hPa, which it never records, and is titled as the iPhone's.
    @Test func onAnIPadWithABarometerTheBarometersLineIsTheIPhonesSteadyOneTitledFromYourIPhone() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let readings = [
                    PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: now - 7_200, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: now - 3_600, source: .weather)
                ] + (1 ... 30).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 1_013, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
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
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                // The iPad's own barometer would read 1000 hPa if it were ever started.
                let altimeter = MockAltimeter()
                let updates = MockAltimeterUpdates()
                given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
                given(altimeter).authorizationStatus.willReturn(.authorized)
                given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                    handler(.success(AltimeterSample(pressure: 100, timestamp: now)))
                    return updates
                }
                given(updates).stop().willReturn()
                Container.barometerAltimeter.register { altimeter }
                let deviceModel = MockDeviceModel()
                given(deviceModel).isIPad.willReturn(true)
                Container.barometerDeviceModel.register { deviceModel }
                Container.barometerService.useProduction()
                try await Container.pressureHistoryStore().append(readings).execute()
                let expectedTimelineTitle = "Barometer, from your iPhone, over time"
                let expectedPressures: Set<Double> = [1_013]
                var actualTimelineTitle: String?
                var actualPressures: Set<Double> = []

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.deviceName, "iPad")
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTimelineTitle = try view.find(text: expectedTimelineTitle).string()
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .barometer })
                        let points = try panel.actualView().timeline.segments.flatMap(\.points)
                        actualPressures = Set(points.map { $0.pressure.converted(to: .hectopascals).value.rounded() })
                    }
                }

                #expect(actualTimelineTitle == expectedTimelineTitle)
                #expect(actualPressures == expectedPressures)
                verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
            }
        }
    }
}
