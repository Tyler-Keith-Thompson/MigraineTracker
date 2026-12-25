import BazelSnapshotTesting
import DesignSystem
import Foundation
import InsightsModule
import MigraineLog
import SnapshotTesting
import SwiftUI
import Testing
import TrainingSetModule
import UIKit
@testable import InsightsFeature

// Two of the latest migraines' cards, open, on an iPhone: one noted with stress, showing the heart rate
// variability and the resting heart rate beside the usual and the night; one with poor sleep, showing
// the night in detail and its times against the usual. Light and dark, at the smallest and largest
// text sizes, each as tall as it lays out.
@MainActor
@Suite(.serialized)
struct InsightsEpisodeHealthSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func cardsWithTheHealthFiguresBeforeEachMigraine(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) {
        let units = InsightUnits(
            pressureUnit: .inchesOfMercury, temperatureUnit: .fahrenheit, locale: Locale(identifier: "en_US"), calendar: TrainingSet.gregorianInGMT
        )
        let none = BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 0)
        let stressed = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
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
        let sleptBadly = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_286_800),
            pressure: 1_013.5,
            around: [
                QuantityChange(quantity: .pressure, change: -5.8, rate: none),
                QuantityChange(quantity: .temperature, change: -11, rate: BaseRate(ordinaryDays: 27, exposedOrdinaryDays: 27))
            ],
            low: LowAhead(
                startLevel: 1_013.5,
                lowLevel: 1_003.7,
                hoursToLow: 15,
                hoursKnown: 24,
                roseAfter: true,
                isLowestOfWeek: true,
                isBelowTenthPercentile: true
            )
        )
        let stress = EpisodeHealth(
            noted: [.stress],
            figures: [
                HealthFigure(measure: .heartRateVariability, value: 38, usual: 52),
                HealthFigure(measure: .restingHeartRate, value: 64, usual: 58),
                HealthFigure(measure: .sleep, value: 5.5, usual: nil)
            ]
        )
        let poorSleep = EpisodeHealth(
            noted: [.poorSleep],
            figures: [
                HealthFigure(measure: .sleep, value: 4.75, usual: nil),
                HealthFigure(measure: .deepSleep, value: 0.6, usual: 1.1),
                HealthFigure(measure: .awake, value: 0.75, usual: nil),
                HealthFigure(measure: .bedtime, value: 1 + 10.0 / 60, usual: nil),
                HealthFigure(measure: .wakeTime, value: -40.0 / 60, usual: nil)
            ]
        )
        let width: CGFloat = 390
        let cards = VStack(alignment: .leading, spacing: 10) {
            EpisodeCard(weather: stressed, units: units, isOpen: .constant(true), health: stress)
            EpisodeCard(weather: sleptBadly, units: units, isOpen: .constant(true), health: poorSleep)
        }
        .padding(20)
        .frame(width: width)
        .background(Color.surface)
        .environment(\.dynamicTypeSize, dynamicTypeSize)
        .environment(\.colorScheme, colorScheme)
        .environment(\.locale, Locale(identifier: "en_US"))
        let controller = UIHostingController(rootView: cards)
        let height = controller.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height.rounded(.up)

        assertBazelSnapshot(
            of: controller,
            as: .image(
                on: ViewImageConfig(safeArea: .zero, size: CGSize(width: width, height: height), traits: .init()),
                perceptualPrecision: 0.98,
                traits: UITraitCollection { traits in
                    traits.horizontalSizeClass = .compact
                    traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                    traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                }
            ),
            named: "\(colorScheme)-\(dynamicTypeSize)"
        )
    }
}
