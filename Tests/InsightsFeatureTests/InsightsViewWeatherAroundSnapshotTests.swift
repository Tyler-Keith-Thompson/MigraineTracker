import Afluent
import AfluentTesting
import BarometerService
import BazelSnapshotTesting
import CalendarService
import DependencyInjection
import InsightsModule
import Foundation
import MigraineLog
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
@testable import InsightsFeature

// The early look over a week shaped like the one the owner sent (numbers made up, in GMT): the
// summary of what two migraines had in common and the card for each, light and dark, the whole
// screen at the smallest text size on an iPhone and on an iPad in a regular width; at the largest
// text size the screen runs to tens of thousands of points, so the summary and one card are
// pinned on their own there, each as tall as it lays out. A month of
// ordinary weather from Nov 20: the pressure at 1,016 hPa, the temperature 2 °C either side of
// 10 °C, the humidity 8 points either side of 60%. Migraines logged at 19:20 on Dec 14 and 22:10 on
// Dec 19: over the 6 hours to each the temperature drops 10 °C and the humidity rises 25 points,
// and from 18 hours before the pressure falls to 1,013.5 hPa, then 15 more hours to 1,003.7 and
// 1,004.4, and climbs back over 48. On Dec 12 the temperature drops 12 °C and the humidity rises 30
// points by 07:00, while the pressure stops at 1,014. The writer returns the template's words. Each
// renders in a window of the test host's scene, tall enough for the whole screen, and waits until
// the summary shows.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsViewWeatherAroundSnapshotTests {
    // The whole screen at the smallest text size, on an iPhone and, in a regular width, an iPad.
    @Test(arguments: [ColorScheme.light, .dark], [false, true])
    func insightsViewWithTheWeatherAroundTwoMigraines(colorScheme: ColorScheme, onIPad: Bool) async throws {
        let dynamicTypeSize = DynamicTypeSize.xSmall
        try await withTestContainer {
            let first = 498_648
            let last = 499_391
            let episodeHours = [499_243, 499_366]
            let troughs = [1_003.7, 1_004.4]
            let partial = 499_183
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
            func turn(_ hour: Int, size: Double, partialSize: Double) -> Double {
                for episode in episodeHours {
                    let offset = hour - episode
                    if (-6 ... 0).contains(offset) {
                        return size * Double(offset + 6) / 6
                    }
                    if (1 ... 24).contains(offset) {
                        return size * Double(24 - offset) / 24
                    }
                }
                let offset = hour - partial
                if (-6 ... 0).contains(offset) {
                    return partialSize * Double(offset + 6) / 6
                }
                if (1 ... 24).contains(offset) {
                    return partialSize * Double(24 - offset) / 24
                }
                return 0
            }
            let history: [PressureHistoryEntry] = (first ... last).map { hour in
                .reading(
                    PressureReading(
                        pressure: Measurement(value: pressure(hour), unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: Double(hour) * 3_600),
                        source: .weather,
                        conditions: WeatherConditions(
                            temperature: Measurement(
                                value: 10 + 2 * cos(Double(hour % 24 - 15) / 24 * 2 * .pi) + turn(hour, size: -10, partialSize: -12),
                                unit: .celsius
                            ),
                            relativeHumidity: 60 + 8 * cos(Double(hour % 24 - 4) / 24 * 2 * .pi) + turn(hour, size: 25, partialSize: 30)
                        )
                    )
                )
            }
            let entries = [1_797_718_200.0, 1_797_276_000].map { MigraineEntry(start: Date(timeIntervalSince1970: $0)) }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_809_400))
            Container.migraineLogClock.register { clock }
            let migraineLog = MockMigraineLogStore()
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
            given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let calendarService = MockCalendarService()
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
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
            window.frame = CGRect(x: 0, y: 0, width: width, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "weatherSummary") }) != nil,
                timeout: .seconds(5)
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

    // The summary and the card of the latest migraine alone at the largest text size, an iPhone's
    // width and an iPad's, each as tall as it lays out: the owner's week as InsightsWeatherCopyTests
    // gives it, the card's numbers as the week above gives them.
    @Test(arguments: [ColorScheme.light, .dark], [false, true])
    func theSummaryAndACardAtTheLargestTextSize(colorScheme: ColorScheme, onIPad: Bool) throws {
        let dynamicTypeSize = DynamicTypeSize.accessibility5
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let rate = BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 1)
        let summary = WeatherSummary(
            episodes: 2,
            changes: [
                SharedChange(event: .pressureFellOverTwelveHours, episodes: 2, typicalSize: -4.4, rate: rate),
                SharedChange(event: .pressureLow, episodes: 2, typicalSize: 1_004.05, rate: rate),
                SharedChange(event: .temperatureDroppedOverSixHours, episodes: 2, typicalSize: -11.6, rate: rate),
                SharedChange(event: .humidityRoseOverSixHours, episodes: 2, typicalSize: 29, rate: rate),
                SharedChange(event: .pressureFellAsAirCooledAndDampened, episodes: 2, typicalSize: nil, rate: rate)
            ],
            low: SharedLow(episodes: 2, typicalHours: 15, typicalLevel: 1_004.05, lowestOfWeek: 2, belowTenthPercentile: 2),
            nearMiss: NearMiss(
                hour: Date(timeIntervalSince1970: 1_797_577_200),
                matched: [.temperatureDroppedOverSixHours, .humidityRoseOverSixHours],
                missed: [.pressureFellOverTwelveHours, .pressureLow, .pressureFellAsAirCooledAndDampened],
                matchedLow: false,
                low: LowAhead(
                    startLevel: 1_014,
                    lowLevel: 1_014,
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
        let none = BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 0)
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
            pressure: 1_013.5,
            before: [
                ChangeBefore(quantity: .pressure, hours: 3, change: -0.4, rate: nil),
                ChangeBefore(quantity: .pressure, hours: 6, change: -0.8, rate: none),
                ChangeBefore(quantity: .pressure, hours: 12, change: -1.7, rate: none),
                ChangeBefore(quantity: .pressure, hours: 24, change: -2.5, rate: BaseRate(ordinaryDays: 26, exposedOrdinaryDays: 1)),
                ChangeBefore(quantity: .temperature, hours: 3, change: -6.6, rate: none),
                ChangeBefore(quantity: .temperature, hours: 6, change: -12.1, rate: none),
                ChangeBefore(quantity: .temperature, hours: 12, change: -11.2, rate: none),
                ChangeBefore(quantity: .temperature, hours: 24, change: -5.6, rate: BaseRate(ordinaryDays: 26, exposedOrdinaryDays: 0)),
                ChangeBefore(quantity: .humidity, hours: 3, change: 18, rate: none),
                ChangeBefore(quantity: .humidity, hours: 6, change: 33, rate: none),
                ChangeBefore(quantity: .humidity, hours: 12, change: 25, rate: none),
                ChangeBefore(quantity: .humidity, hours: 24, change: 14, rate: BaseRate(ordinaryDays: 26, exposedOrdinaryDays: 0))
            ],
            after: [
                EventOccurrence(event: .pressureFellOverTwelveHours, size: -5.4, rate: none),
                EventOccurrence(event: .temperatureDroppedOverSixHours, size: -10.6, rate: BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 1))
            ],
            hoursAfterKnown: 8,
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
        let width: CGFloat = onIPad ? 1_194 : 390
        let card = VStack(alignment: .leading, spacing: 24) {
            PatternCard(
                sentence: InsightsCopy.summary(summary, kind: .migraine, units: units) ?? "",
                certainty: InsightsCopy.certainty(.tooEarlyToTell, episodes: 2, kind: .migraine)
            )
            EpisodeCard(weather: weather, kind: .migraine, units: units)
        }
        .padding(24)
        .frame(width: width)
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
}
