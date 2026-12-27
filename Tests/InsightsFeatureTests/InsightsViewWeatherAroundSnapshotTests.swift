import Afluent
import AfluentTesting
import Announcements
import BarometerService
import BazelSnapshotTesting
import CalendarService
import Clocks
import DependencyInjection
import DesignSystem
import Foundation
import HealthService
import Hunches
import InsightsModule
import MigraineLog
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SnapshotTesting
import SummaryWriting
import SwiftUI
import Testing
import TrainingSetModule
import UIKit
import ViewInspector
import WeatherHistory
@testable import InsightsFeature

// The early look over a month shaped like the one the owner sent (numbers made up, in GMT): the
// summary of what two migraines had in common and the card for each, light and dark, the whole
// screen at the smallest text size on an iPhone and on an iPad in a regular width; at the largest
// text size the summary and one card are pinned on their own, each as tall as it lays out. From
// Nov 20, every night the temperature drops 11 °C from 20 °C over 18:00 to midnight and the
// humidity rises 30 points from 50%, both holding until 06:00 and back by noon. The pressure holds
// at 1,016 hPa but around two migraines, logged at 22:20 on Dec 14 and 22:10 on Dec 19, the first
// entry logged: from 18 hours before each it falls to 1,013.5 at the logged hour, then 15 more
// hours to 1,003.7 and 1,004.4, and climbs back over 48. On Dec 17 it falls 2 hPa over the 12 hours
// to 21:00 and climbs back over 12. The writer returns the template's words. Each renders in a
// window of the test host's scene, tall enough for the whole screen, and waits until the summary
// shows.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct InsightsViewWeatherAroundSnapshotTests {
    // The whole screen at the smallest text size, on an iPhone and, in a regular width, an iPad.
    @Test(arguments: [ColorScheme.light, .dark], [false, true])
    func insightsViewWithTheWeatherAroundTwoMigraines(colorScheme: ColorScheme, onIPad: Bool) async throws {
        let dynamicTypeSize = DynamicTypeSize.xSmall
        try await withTestContainer {
            let first = 498_648
            let last = 499_391
            let episodeHours = [499_246, 499_366]
            let troughs = [1_003.7, 1_004.4]
            let partial = 499_317
            func pressure(_ hour: Int) -> Double {
                for (episode, trough) in zip(episodeHours, troughs) {
                    let offset = hour - episode
                    if (-18 ... 0).contains(offset) {
                        return 1_016 - 2.5 * Double(offset + 18) / 18
                    }
                    if (1 ... 15).contains(offset) {
                        return 1_013.5 - (1_013.5 - trough) * Double(offset) / 15
                    }
                    if (16 ... 63).contains(offset) {
                        return trough + (1_016 - trough) * Double(offset - 15) / 48
                    }
                }
                let offset = hour - partial
                if (-12 ... 0).contains(offset) {
                    return 1_016 - 2 * Double(offset + 12) / 12
                }
                if (1 ... 12).contains(offset) {
                    return 1_014 + 2 * Double(offset) / 12
                }
                return 1_016
            }
            func night(_ hour: Int) -> Double {
                let clock = hour % 24
                switch clock {
                case 18 ..< 24: return Double(clock - 18) / 6
                case 0 ..< 6: return 1
                case 6 ..< 12: return Double(12 - clock) / 6
                default: return 0
                }
            }
            let history: [PressureHistoryEntry] = (first ... last).map { hour in
                .reading(
                    PressureReading(
                        pressure: Measurement(value: pressure(hour), unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: Double(hour) * 3_600),
                        source: .weather,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 20 - 11 * night(hour), unit: .celsius),
                            relativeHumidity: 50 + 30 * night(hour)
                        )
                    )
                )
            }
            let entries = [1_797_718_200.0, 1_797_286_800].map { MigraineEntry(start: Date(timeIntervalSince1970: $0)) }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_809_400))
            Container.migraineLogClock.register { clock }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).revision.willReturn(0)
            // Opened once the screen's task reads the log: by then the screen has appeared and listens
            // for the inspection, which a notice sent earlier would miss for good.
            let asked = SingleValueSubject<Void>()
            given(migraineLog).entries(in: .any).willProduce { _ in
                DeferredTask {
                    try? asked.send()
                    return entries
                }.eraseToAnyUnitOfWork()
            }
            Container.migraineLogStore.register { migraineLog }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let summaryWriter = MockSummaryWriter()
            given(summaryWriter).write(.any).willProduce { draft in draft.template }
            Container.summaryWriter.register { summaryWriter }
            Container.announcementService.useProduction()
            Container.insightsModel.useProduction()
            Container.calendarUsePreference.register {
                let on = MockCalendarUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.healthUsePreference.register {
                let on = MockHealthUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.medicationUsePreference.register {
                let on = MockMedicationUsePreference()
                given(on).isOn.willReturn(true)
                return on
            }
            Container.hunchStore.register {
                let none = MockHunchStore()
                given(none).revision.willReturn(0)
                given(none).hunches().willProduce { DeferredTask { [Hunch]() }.eraseToAnyUnitOfWork() }
                return none
            }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.hunchNotificationPreference.register {
                let off = MockHunchNotificationPreference()
                given(off).isOn.willReturn(false)
                return off
            }
            Container.insightsClock.register { AnyClock(TestClock()) }
            let width: CGFloat = onIPad ? 1_194 : 390
            let height: CGFloat = onIPad ? 1_500 : 2_300

            let sut = InsightsView()
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.horizontalSizeClass = onIPad ? .regular : .compact
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: width, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "weatherSummary") }) != nil,
                timeout: .seconds(60)
            )

            let device = onIPad ? ViewImageConfig.iPadPro11(.landscape) : ViewImageConfig.iPhone13
            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(safeArea: device.safeArea, size: CGSize(width: width, height: height), traits: device.traits),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = onIPad ? .regular : .compact
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(onIPad ? "iPad" : "iPhone")"
            )
        }
    }

    // The summary and the card of the latest migraine alone, open, at the largest text size, an
    // iPhone's width and an iPad's, each as tall as it lays out: the owner's month as
    // InsightsWeatherCopyTests gives it, logged from long before, so its rates qualify it.
    @Test(arguments: [ColorScheme.light, .dark], [false, true])
    func theSummaryAndACardAtTheLargestTextSize(colorScheme: ColorScheme, onIPad: Bool) throws {
        let dynamicTypeSize = DynamicTypeSize.accessibility5
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let starts = [Date(timeIntervalSince1970: 1_797_718_200), Date(timeIntervalSince1970: 1_797_286_800)]
        let none = BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 0)
        let weather = EpisodeWeather(
            start: starts[0],
            pressure: 1_013.5,
            around: [
                QuantityChange(quantity: .pressure, change: -5.4, rate: none),
                QuantityChange(quantity: .temperature, change: -11, rate: BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 27)),
                QuantityChange(quantity: .humidity, change: 30, rate: BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 26))
            ],
            low: LowAhead(
                startLevel: 1_013.5,
                lowLevel: 1_004.4,
                hoursToLow: 15,
                hoursKnown: 24,
                roseAfter: true,
                isLowestOfWeek: true,
                isBelowTenthPercentile: true
            )
        )
        let around = WeatherAround(
            episodes: [weather],
            summary: WeatherSummary(
                starts: starts,
                changes: [
                    SharedChange(change: .pressureFell, episodes: 2, typicalSize: -5.8, rate: none),
                    SharedChange(change: .temperatureFell, episodes: 2, typicalSize: -11, rate: BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 27)),
                    SharedChange(change: .humidityRose, episodes: 2, typicalSize: 30, rate: BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 25))
                ],
                together: 2,
                low: SharedLow(episodes: 2, typicalHours: 15, typicalLevel: 1_004.05, lowestOfWeek: 2, belowTenthPercentile: 2),
                nearMiss: NearMiss(
                    hour: Date(timeIntervalSince1970: 1_797_544_800),
                    matched: [.temperatureFell, .humidityRose],
                    missed: [.pressureFell],
                    matchedLow: false,
                    low: LowAhead(
                        startLevel: 1_014.17,
                        lowLevel: 1_014.17,
                        hoursToLow: 0,
                        hoursKnown: 24,
                        roseAfter: true,
                        isLowestOfWeek: false,
                        isBelowTenthPercentile: false
                    ),
                    fellBefore: true
                ),
                checked: 26
            )
        )
        let width: CGFloat = onIPad ? 1_194 : 390
        let card = VStack(alignment: .leading, spacing: 24) {
            WeatherSummaryParagraph(
                summary: InsightsCopy.summary(around, kind: .migraine, units: units) ?? "",
                certainty: InsightsCopy.certainty(.tooEarlyToTell, episodes: 2, kind: .migraine),
                level: .tooEarlyToTell
            )
            EpisodeCard(weather: weather, units: units, isOpen: .constant(true))
        }
        .padding(24)
        .frame(width: width)
        .background(Color.surface)
        .environment(\.dynamicTypeSize, dynamicTypeSize)
        .environment(\.colorScheme, colorScheme)
        .environment(\.locale, Locale(identifier: "en_US"))
        let controller = UIHostingController(rootView: card)
        let height = controller.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height.rounded(.up)

        assertBazelSnapshot(
            of: controller,
            as: .image(
                on: ViewImageConfig(safeArea: .zero, size: CGSize(width: width, height: height), traits: .init()),
                perceptualPrecision: 0.98,
                traits: UITraitCollection { traits in
                    traits.horizontalSizeClass = onIPad ? .regular : .compact
                    traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                    traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                }
            ),
            named: "\(colorScheme)-\(onIPad ? "iPad" : "iPhone")"
        )
    }

    // The same card closed, then open, at the default text size in light mode on an iPhone: the open
    // one adds the next day and how rare its change was.
    @Test func aCardClosedAndOpenAtTheDefaultTextSize() throws {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let starts = [Date(timeIntervalSince1970: 1_797_718_200), Date(timeIntervalSince1970: 1_797_286_800)]
        let none = BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 0)
        let weather = EpisodeWeather(
            start: starts[0],
            pressure: 1_013.5,
            around: [
                QuantityChange(quantity: .pressure, change: -5.4, rate: none),
                QuantityChange(quantity: .temperature, change: -11, rate: BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 27)),
                QuantityChange(quantity: .humidity, change: 30, rate: BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 26))
            ],
            low: LowAhead(
                startLevel: 1_013.5,
                lowLevel: 1_004.4,
                hoursToLow: 15,
                hoursKnown: 24,
                roseAfter: true,
                isLowestOfWeek: true,
                isBelowTenthPercentile: true
            )
        )
        let width: CGFloat = 390
        let card = VStack(alignment: .leading, spacing: 10) {
            EpisodeCard(weather: weather, units: units, isOpen: .constant(false))
            EpisodeCard(weather: weather, units: units, isOpen: .constant(true))
        }
        .padding(24)
        .frame(width: width)
        .background(Color.surface)
        .environment(\.dynamicTypeSize, .large)
        .environment(\.colorScheme, .light)
        .environment(\.locale, Locale(identifier: "en_US"))
        let controller = UIHostingController(rootView: card)
        let height = controller.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height.rounded(.up)

        assertBazelSnapshot(
            of: controller,
            as: .image(
                on: ViewImageConfig(safeArea: .zero, size: CGSize(width: width, height: height), traits: .init()),
                perceptualPrecision: 0.98,
                traits: UITraitCollection { traits in
                    traits.horizontalSizeClass = .compact
                    traits.preferredContentSizeCategory = .large
                    traits.userInterfaceStyle = .light
                }
            ),
            named: "light-large"
        )
    }
}
