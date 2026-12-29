import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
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
@testable import AllWeatherChart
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
        (true, "iPad", "Barometer, from your iPad and iPhone", "Barometer pressure from your iPad and iPhone"),
        (false, "iPad", "Barometer, from your iPhone", "Barometer pressure from your iPhone")
    ])
    func theBarometersLineItsMomentAndHistogramNameTheDeviceItIsOnOrTheIPhoneOnADeviceWithNoBarometer(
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
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(isAvailable)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(readings).execute()
                let expectedTimelineTitle = expectedTitle
                let expectedChartLabel = "\(expectedSpokenName) over time, past week"
                let expectedHistogramLabel = "\(expectedSpokenName), past week"
                // What VoiceOver says of the barometer in a moment selected among its readings.
                let expectedSpokenReading = "\(expectedSpokenName) 840 hectopascals"
                var actualTimelineTitle: String?
                var actualHistogramTitle: String?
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
                            try view.find(viewWithAccessibilityIdentifier: "histograms").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualTimelineTitle = try view.find(ChartHeader.self).actualView().title
                        let histogram = try view.find(PressureHistogramPanel.self) { try $0.actualView().histogram.source == .barometer }
                        actualHistogramTitle = try histogram.find(text: expectedTitle).string()
                        actualChartLabel = try view.find(viewWithAccessibilityIdentifier: "barometerTimeline").accessibilityLabel().string()
                        actualHistogramLabel = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram").accessibilityLabel().string()
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .barometer })
                        try panel.actualView().scrub(.drag(now.addingTimeInterval(-600)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualSpokenMoment = try view.find(viewWithAccessibilityIdentifier: "barometerTimeline").accessibilityValue().string()
                    }
                }

                #expect(actualTimelineTitle == expectedTimelineTitle)
                #expect(actualHistogramTitle == expectedTitle)
                #expect(actualChartLabel == expectedChartLabel)
                #expect(actualHistogramLabel == expectedHistogramLabel)
                #expect(actualSpokenMoment?.contains(expectedSpokenReading) == true)
            }
        }
    }

    // An iPad whose hardware has a barometer charts the merged series: the iPhone's synced readings,
    // steady at 1013 hPa at home for minutes 30 to 21 and 10 to 1 before now, and its own at 1000
    // hPa at home for minutes 20 to 11, which the iPhone missed. The line breaks where the device
    // switches, three segments, none joining 1013 and 1000; an iPad reading 77 km away at minute 35
    // isn't drawn. The title names both devices.
    @Test func onAnIPadWithABarometerTheLineBreaksWhereTheDeviceSwitchesAndNamesBoth() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let home = Coordinate(latitude: 39.74, longitude: -104.99)
                let readings = [
                    PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: now - 7_200, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: now - 3_600, source: .weather),
                    PressureReading(
                        pressure: Measurement(value: 990, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-35 * 60),
                        source: .barometer,
                        location: Coordinate(latitude: 39.66, longitude: -105.88),
                        deviceFamily: .iPad
                    )
                ] + (1 ... 30).map { minute in
                    let isTheIPads = (11 ... 20).contains(minute)
                    return PressureReading(
                        pressure: Measurement(value: isTheIPads ? 1_000 : 1_013, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer,
                        location: home,
                        deviceFamily: isTheIPads ? .iPad : .iPhone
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
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                // The iPad's own barometer, which the screen doesn't read.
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
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(readings).execute()
                let expectedTimelineTitle = "Barometer, from your iPad and iPhone"
                let expectedSegments: [[Double]] = [
                    [Double](repeating: 1_013, count: 10),
                    [Double](repeating: 1_000, count: 10),
                    [Double](repeating: 1_013, count: 10)
                ]
                let expectedFamilies: [DeviceFamily?] = [.iPhone, .iPad, .iPhone]
                var actualTimelineTitle: String?
                var actualSegments: [[Double]] = []
                var actualFamilies: [DeviceFamily?] = []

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualTimelineTitle = try view.find(ChartHeader.self).actualView().title
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .barometer })
                        let segments = try panel.actualView().timeline.segments
                        actualSegments = segments.map { $0.points.map { $0.pressure.converted(to: .hectopascals).value.rounded() } }
                        actualFamilies = segments.map(\.deviceFamily)
                    }
                }

                #expect(actualTimelineTitle == expectedTimelineTitle)
                #expect(actualSegments == expectedSegments)
                #expect(actualFamilies == expectedFamilies)
            }
        }
    }
}
