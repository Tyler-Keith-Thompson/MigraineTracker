import Afluent
import AfluentTesting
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
import PressureHistory
import PressureUnits
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import ViewInspector
import WeatherHistory
@testable import HomeFeature

// The fullest home screen, the weather with its forecast, the barometer, a high risk and the offer of
// a notification, at the default text size: on a 6.1-inch iPhone (393 by 852 points) in light and
// dark, and on the narrowest, an iPhone SE's 375 by 667, in light. Each pins that the screen's job
// fits without scrolling and that no line wraps at the narrowest width. See HomeViewSnapshotTests.swift
// for the traits each sets and why these need no serial executor.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HomeViewFitSnapshotTests {
    enum Screen: String, CaseIterable, CustomStringConvertible {
        case iPhone61Light
        case iPhone61Dark
        case iPhoneSELight

        var description: String { rawValue }

        var size: CGSize {
            switch self {
            case .iPhone61Light, .iPhone61Dark: CGSize(width: 393, height: 852)
            case .iPhoneSELight: CGSize(width: 375, height: 667)
            }
        }

        var safeArea: UIEdgeInsets {
            switch self {
            case .iPhone61Light, .iPhone61Dark: UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0)
            case .iPhoneSELight: UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0)
            }
        }

        var colorScheme: ColorScheme {
            self == .iPhone61Dark ? .dark : .light
        }
    }

    @Test(arguments: Screen.allCases)
    func homeViewFullestAtTheDefaultTextSize(screen: Screen) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_320)
            let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
            let history = [(-24, 1_020.0), (-18, 1_019.0), (-12, 1_018.2), (-6, 1_016.4), (-3, 1_015.0)].map { offset, pressure in
                PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(offset) * 3_600),
                    source: .weather
                )
            } + [PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather, location: place)]
            // 6.8 hPa, 0.20 inHg, below the newest reading by 3:42 AM the next day.
            let forecastHours = [(1, 1_012.0), (6, 1_009.0), (12, 1_006.45), (18, 1_007.0), (24, 1_008.0)]
            let forecast = WeatherForecast(readings: forecastHours.map { offset, pressure in
                PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(offset) * 3_600),
                    source: .forecast,
                    location: place
                )
            })
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { forecast }.eraseToAnyUnitOfWork()
            }
            let reading = PressureReading(pressure: Measurement(value: 84.36, unit: .kilopascals), timestamp: now, source: .barometer)
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let saved = SingleValueSubject<Void>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
            given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register { historyStore }
            let locationService = MockLocationService()
            given(locationService).currentLocation().willProduce {
                DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            Container.weatherForecastService.register { forecastService }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            // Not asked yet, so loading the screen writes nothing to Health.
            let healthService = MockHealthService()
            given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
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
            let defaults = try #require(UserDefaults(suiteName: "HomeViewFitSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.assessed([
                        PainKind.migraine.category: .risk(MigraineRisk(
                            probability: 0.9,
                            median: 0.9,
                            interval: 0.9 ... 0.9,
                            usualProbability: 0.4,
                            migrainesLogged: 6
                        )),
                        PainKind.headache.category: .risk(MigraineRisk(
                            probability: 0.6,
                            median: 0.6,
                            interval: 0.6 ... 0.6,
                            usualProbability: 0.4,
                            migrainesLogged: 7
                        ))
                    ]))
                    continuation.finish()
                }
            }
            given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
            Container.migraineRiskService.register { riskService }
            Container.dataKeySharing.register { MockDataKeySharing() }
            Container.hunchStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            Container.announcementService.useProduction()
            let sut = HomeView()
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = .large
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(screen.colorScheme)
            window.frame = CGRect(origin: .zero, size: screen.size)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            let continuation = try await started.execute()
            continuation.yield(reading)
            try await saved.execute()
            // The trend shows once the history is read, the day ahead once the forecast is, and the
            // risk and its offer once the service and the permission answer, each apart from the
            // readings.
            let inspection = sut.inspection
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(viewWithAccessibilityIdentifier: "pressureOutlook")
                    _ = try view.find(viewWithAccessibilityIdentifier: "notifyMe")
                }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(safeArea: screen.safeArea, size: screen.size, traits: .init()),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = .large
                        traits.userInterfaceStyle = UIUserInterfaceStyle(screen.colorScheme)
                    }
                ),
                named: "\(screen)"
            )
        }
    }
}
