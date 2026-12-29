import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import BazelSnapshotTesting
import Clocks
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
import LocalNotificationsModule
import LocationService
import MigraineLog
import MigraineLogging
@testable import MigrainePrediction
import MigraineRiskService
import Mockable
import OptionalFeatures
import PressureHistory
import PressureUnits
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HomeFeature

// The home screen with the chart of all the weather in the place of the day's curve, at its fullest: seven
// series, the barometer's among them, their forecasts, a migraine logged at 6 AM and a high risk. The tab
// bar is RootFeature's, which this module can't import, so an empty inset as tall as the bar stands in for
// it. On the 6.1-inch iPhone and the iPhone SE at the default text size nothing scrolls, which the scroll
// view's own size says as well as the image; the offer of a notification comes under the risk, and on the
// SE it is what a person scrolls to. See HomeViewSnapshotTests.swift for the traits each sets and
// HomeViewFitSnapshotTests.swift for the waits.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HomeAllWeatherSnapshotTests {
    @Test(arguments: HomeAllWeatherScene.allCases)
    func homeWithAllWeatherInOneChart(scene: HomeAllWeatherScene) async throws {
        try await withTestContainer {
            // Tuesday, December 15, 2026, 3:42 PM UTC.
            let now = Date(timeIntervalSince1970: 1_797_349_320)
            let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
            // A front's fall of the pressure, the temperature's and the humidity's days against each other,
            // and the air worse as the wind drops, by the hour from now.
            func hour(_ hour: Int, from source: PressureSource, at start: Date) -> PressureReading {
                let day: Double = cos((Double(hour) - 0.5) * .pi / 12)
                let front: Double = sin(Double(hour) / 14)
                let pressure: Double = 1_013.25 - 7 * front + 0.8 * sin(Double(hour) * .pi / 6)
                return PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: start.addingTimeInterval(Double(hour) * 3_600),
                    source: source,
                    location: place,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: 8 + 5 * day - 4 * front, unit: .celsius), relativeHumidity: 62 - 16 * day + 10 * front
                    ),
                    airQuality: AirQuality(usAirQualityIndex: 42 + 14 * sin(Double(hour) / 6))
                )
            }
            let weather = (-30 ... 0).map { hour($0, from: .weather, at: now) }
            let threePM = Date(timeIntervalSince1970: 1_797_346_800)
            let forecast = WeatherForecast(readings: (0 ... 30).map { hour($0, from: .forecast, at: threePM) })
            let airForecast = forecast.readings.compactMap { reading in
                reading.airQuality.map { AirQualityReading(timestamp: reading.timestamp, airQuality: $0) }
            }
            // The barometer a constant 12 hPa under the weather, but for six hours it stood 6 hPa higher in.
            let barometer = weather.flatMap { reading in
                (0 ..< 6).map { part in
                    let hours = reading.timestamp.timeIntervalSince(now) / 3_600
                    let departure: Double = (-14 ... -8).contains(hours) ? 6 : 0
                    return PressureReading(
                        pressure: Measurement(value: reading.pressure.value - 12 + departure, unit: .hectopascals),
                        timestamp: reading.timestamp.addingTimeInterval(Double(part - 6) * 600),
                        source: .barometer,
                        location: place
                    )
                }
            }
            let entries = (weather + (scene.showsBarometer ? barometer : [])).sorted { $0.timestamp < $1.timestamp }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).readings(in: .any).willProduce { interval in
                DeferredTask { weather.filter { interval.contains($0.timestamp) } }.eraseToAnyUnitOfWork()
            }
            given(historyStore).entries(in: .any).willProduce { interval in
                DeferredTask { entries.filter { interval.contains($0.timestamp) }.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork()
            }
            given(historyStore).append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in DeferredTask { forecast }.eraseToAnyUnitOfWork() }
            Container.weatherForecastService.register { forecastService }
            let airQualityService = MockAirQualityForecastService()
            given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { airForecast }.eraseToAnyUnitOfWork()
            }
            Container.airQualityForecastService.register { airQualityService }
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
            Container.barometerService.register { barometerService }
            let locationService = MockLocationService()
            given(locationService).currentLocation().willProduce {
                DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let logged = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_314_400))
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).revision.willReturn(0)
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [logged] }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { migraineLog }
            // A month of nights and mornings' heart rate variability, last night's short and low.
            let midnight = Date(timeIntervalSince1970: 1_797_292_800)
            let nights = (-30 ... 0).map { day in
                let start = midnight.addingTimeInterval(Double(day) * 86_400)
                let slept: Double = day == 0 ? 4.2 : 6.5
                return HealthSample(start: start.addingTimeInterval(-3_600), end: start.addingTimeInterval(slept * 3_600), value: 1)
            }
            let heart = (-30 ... 0).map { day in
                let start = midnight.addingTimeInterval(Double(day) * 86_400 + 3 * 3_600)
                return HealthSample(start: start, end: start.addingTimeInterval(60), value: day == 0 ? 38 : 52)
            }
            let samples = scene.sharesHealth ? HealthSamples([.sleep: nights, .heartRateVariability: heart]) : HealthSamples()
            let healthService = MockHealthService()
            given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { samples }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now.addingTimeInterval(60))
            Container.migraineLogClock.register { wallClock }
            Container.homeClock.register { AnyClock(TestClock()) }
            Container.homeModel.useProduction()
            let defaults = try #require(UserDefaults(suiteName: "HomeAllWeatherSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.assessed([
                        PainKind.migraine.category: .risk(MigraineRisk(
                            probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 6
                        ))
                    ]))
                    continuation.finish()
                }
            }
            let permission: NotificationPermission = scene.offersNotifications ? .undecided : .allowed
            given(riskService).notificationPermission().willProduce { DeferredTask { permission }.eraseToAnyUnitOfWork() }
            Container.migraineRiskService.register { riskService }
            Container.dataKeySharing.register { MockDataKeySharing() }
            Container.hunchStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            Container.announcementService.useProduction()

            let sut = HomeView(optionalFeatures: [.allWeatherChart])
            let controller = UIHostingController(
                rootView: sut
                    // At least the tab bar's height at this text size.
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 54) }
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let windowScene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: windowScene)
            window.traitOverrides.preferredContentSizeCategory = scene.textSize
            window.traitOverrides.userInterfaceStyle = scene.style
            window.traitOverrides.horizontalSizeClass = scene.isRegular ? .regular : .compact
            window.traitOverrides.verticalSizeClass = scene == .iPhoneSideways ? .compact : .regular
            window.frame = CGRect(origin: .zero, size: scene.size)
            controller.additionalSafeAreaInsets.top = -max(0, 54 - scene.safeArea.top)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            // The screen is up once it reads the barometer; before then nothing answers an inspection.
            try await started.execute().finish(throwing: .unavailable)
            let inspection = sut.inspection
            let expectedSeries = scene.seriesCount
            // The chart whole: every series in the key, and the air's forecast, which is read last.
            try await wait(
                until: (try? await inspection.inspect { view in
                    let chart = try view.find(OverlaidChart.self).actualView()
                    let entries = try view.find(HomeWeatherKey.self).actualView().entries
                    _ = try view.find(viewWithAccessibilityIdentifier: "pressureOutlook")
                    _ = try view.find(viewWithAccessibilityIdentifier: scene.offersNotifications ? "notifyMe" : "migraineRisk")
                    guard entries.count == expectedSeries, chart.plot.weather.allSatisfy({ !$0.forecast.isEmpty }) else { throw NotDrawnYet() }
                }) != nil,
                timeout: .seconds(60)
            )
            if let hours = scene.selectedHours {
                try await inspection.inspect { view in
                    try view.find(HomeWeatherChart.self).actualView().scrub(.drag(now.addingTimeInterval(hours * 3_600)))
                }
            }

            for pick in scene.picks {
                try await inspection.inspect { view in
                    try view.find(viewWithAccessibilityIdentifier: pick.identifier).button().tap()
                }
            }

            controller.view.layoutIfNeeded()
            var views: [UIView] = [controller.view]
            var scrollView: UIScrollView?
            while scrollView == nil, let view = views.popLast() {
                scrollView = view as? UIScrollView
                views += view.subviews
            }
            let shown = try #require(scrollView)
            let actual = shown.contentSize.height
            let visible = shown.bounds.inset(by: shown.adjustedContentInset).height
            if scene.fits {
                #expect(actual > 0)
                #expect(actual <= visible)
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(safeArea: scene.safeArea, size: scene.size, traits: .init()),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = scene.textSize
                        traits.userInterfaceStyle = scene.style
                        traits.horizontalSizeClass = scene.isRegular ? .regular : .compact
                        traits.verticalSizeClass = scene == .iPhoneSideways ? .compact : .regular
                    }
                ),
                named: "\(scene)",
                redrawsSymbols: scene.textSize == .accessibilityExtraExtraExtraLarge
            )
        }
    }
}

/// The chart lacks a series or a forecast still being read.
private struct NotDrawnYet: Error { }

/// A screen, and what shows on it.
enum HomeAllWeatherScene: String, CaseIterable, CustomStringConvertible {
    case light, dark
    case scrubbedPast, scrubbedForecast
    case noHealth
    case offeringNotifications
    case iPhoneSELight, iPhoneSEDark, iPhoneSEOfferingNotifications
    case xSmall, largestStandard, accessibility5, scrubbedAccessibility5
    case iPadLight, iPadDark, iPhoneSideways
    case twoPickedLight, twoPickedDark, iPhoneSEOnePicked, twoPickedAccessibility5, iPadTwoPicked

    var description: String { rawValue }

    var size: CGSize {
        switch self {
        case .iPhoneSELight, .iPhoneSEDark, .iPhoneSEOfferingNotifications, .iPhoneSEOnePicked: CGSize(width: 375, height: 667)
        case .accessibility5, .scrubbedAccessibility5, .twoPickedAccessibility5: CGSize(width: 393, height: 2_600)
        case .iPadLight, .iPadDark, .iPadTwoPicked: CGSize(width: 1_194, height: 834)
        case .iPhoneSideways: CGSize(width: 932, height: 430)
        default: CGSize(width: 393, height: 852)
        }
    }

    var safeArea: UIEdgeInsets {
        switch self {
        case .iPhoneSELight, .iPhoneSEDark, .iPhoneSEOfferingNotifications, .iPhoneSEOnePicked: UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0)
        case .iPadLight, .iPadDark, .iPadTwoPicked: UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0)
        case .iPhoneSideways: UIEdgeInsets(top: 0, left: 59, bottom: 21, right: 59)
        default: UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0)
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .dark, .iPhoneSEDark, .iPadDark, .twoPickedDark: .dark
        default: .light
        }
    }

    var textSize: UIContentSizeCategory {
        switch self {
        case .xSmall: .extraSmall
        case .largestStandard: .extraExtraExtraLarge
        case .accessibility5, .scrubbedAccessibility5, .twoPickedAccessibility5: .accessibilityExtraExtraExtraLarge
        default: .large
        }
    }

    var isRegular: Bool { self == .iPadLight || self == .iPadDark || self == .iPadTwoPicked || self == .iPhoneSideways }
    var sharesHealth: Bool { self != .noHealth }
    var showsBarometer: Bool { self != .noHealth }
    var seriesCount: Int { self == .noHealth ? 4 : 7 }
    var offersNotifications: Bool { self == .offeringNotifications || self == .iPhoneSEOfferingNotifications }

    /// How many hours from now the finger is, or nil for none.
    var selectedHours: Double? {
        switch self {
        case .scrubbedPast, .scrubbedAccessibility5: -10
        case .scrubbedForecast: 9
        default: nil
        }
    }

    /// The series tapped in the key.
    var picks: [OverlaidSeries] {
        switch self {
        case .twoPickedLight, .twoPickedDark, .twoPickedAccessibility5, .iPadTwoPicked: [.weather(.pressure), .weather(.temperature)]
        case .iPhoneSEOnePicked: [.weather(.humidity)]
        default: []
        }
    }

    /// Whether nothing scrolls: at the default text size and under, on an iPhone held upright, but on the SE
    /// with the offer. On the iPad the risk's card scrolls by a few points, as it does under the curve.
    var fits: Bool {
        switch self {
        case .iPhoneSEOfferingNotifications, .largestStandard, .accessibility5, .scrubbedAccessibility5, .twoPickedAccessibility5,
             .iPadLight, .iPadDark, .iPadTwoPicked, .iPhoneSideways:
            false
        default: true
        }
    }
}
