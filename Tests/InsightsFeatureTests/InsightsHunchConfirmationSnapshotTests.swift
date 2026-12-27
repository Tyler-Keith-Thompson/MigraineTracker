import Afluent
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
import WeatherHistory
@testable import InsightsFeature

// The hunches' section once one is kept, "Hunch saved" in its card over Edit and Delete, and once one
// is deleted, "Hunch deleted" after the card before it. Light and dark, at the default text size and
// the largest. See InsightsHunchesSnapshotTests.swift for how the section is made and drawn.
@MainActor
@Suite(.serialized)
struct InsightsHunchConfirmationSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.large, .accessibility5])
    func hunchKept(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).revision.willReturn(0)
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { migraineLog }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            Container.healthService.register { healthService }
            Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            Container.summaryWriter.register { MockSummaryWriter() }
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
            Container.hunchStore.register { MockHunchStore() }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(false)
            Container.hunchNotificationPreference.register { hunchPreference }
            Container.insightsClock.register { AnyClock(TestClock()) }
            let units = InsightUnits(
                pressureUnit: .inchesOfMercury,
                temperatureUnit: .fahrenheit,
                locale: Locale(identifier: "en_US"),
                calendar: TrainingSet.gregorianInGMT
            )
            let owners = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                ),
                HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 20.0 * 5 / 9),
                HunchCondition(series: .relativeHumidity, measure: .twentyFourHourChange, direction: .atOrAbove, threshold: 20)
            ])
            let barometer = try Hunch(kinds: .all, conditions: [
                HunchCondition(
                    series: .barometer,
                    measure: .threeHourChange,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 0.1, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            // A hundred days of the weather by the hour, ordinary (1,013 hPa, 15 °C, 50%) but for
            // two stormy spells (1,000 hPa, 0 °C, 85%): the six hours up to the first migraine, 40
            // days ago, and a day and a half ago; the forecast has a third the day after tomorrow.
            // The second migraine, 70 days ago, saw none, and nor did any ordinary day.
            let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
            let first = lastHour - 40 * 86_400
            let starts = [Date(timeIntervalSince1970: first + 1_200), Date(timeIntervalSince1970: lastHour - 70 * 86_400 + 1_200)]
            let entries = starts.map { MigraineEntry(start: $0) }
            let stormy = Set(stride(from: first - 6 * 3_600, through: first, by: 3_600))
                .union(stride(from: lastHour - 36 * 3_600, through: lastHour - 30 * 3_600, by: 3_600))
                .union(stride(from: lastHour + 36 * 3_600, through: lastHour + 38 * 3_600, by: 3_600))
            let place = Coordinate(latitude: 40.7, longitude: -74.0)
            func reading(at time: TimeInterval, source: PressureSource) -> PressureReading {
                let storm = stormy.contains(time)
                return PressureReading(
                    pressure: Measurement(value: storm ? 1_000 : 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: time),
                    source: source,
                    location: place,
                    conditions: WeatherConditions(temperature: Measurement(value: storm ? 0 : 15, unit: .celsius), relativeHumidity: storm ? 85 : 50)
                )
            }
            let history = stride(from: lastHour - 100 * 86_400, to: lastHour, by: 3_600)
                .map { PressureHistoryEntry.reading(reading(at: $0, source: .weather)) }
            let forecast = stride(from: lastHour, through: lastHour + 72 * 3_600, by: 3_600).map { reading(at: $0, source: .forecast) }
            let hours = Date(timeIntervalSince1970: lastHour - 100 * 86_400) ..< now
            let examples = try TrainingSet(entries: history, migraineStarts: [], hours: hours).examples
            let forecastHours = try TrainingSet(
                entries: history,
                migraineStarts: [],
                hours: now.addingTimeInterval(-86_400) ..< now,
                forecast: forecast
            ).forecastHours
            let insights = try [owners, barometer].map { hunch in
                HunchInsight(
                    hunch: hunch,
                    check: try HunchCheck(
                        hunch: hunch,
                        examples: examples,
                        forecastHours: forecastHours,
                        entries: entries,
                        calendar: TrainingSet.gregorianInGMT,
                        now: now
                    )
                )
            }
            let section = HunchesSection(
                shown: .checked(insights, forecastRead: true),
                kinds: .only(PainKind.migraine.category),
                units: units,
                deviceName: "iPhone",
                model: Container.insightsModel(),
                locale: Locale(identifier: "en_US"),
                announcements: Container.announcementService(),
                editing: .constant(.kept(owners.id)),
                removal: .constant(.idle),
                alertStep: .constant(.on),
                isOpen: .constant(true)
            )
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 5_000 : 1_000

            let controller = UIHostingController(
                rootView: ScrollView { section.padding(16) }.background(Color.surface)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: CGSize(width: 390, height: height), traits: .init()),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.large, .accessibility5])
    func hunchRemoved(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        try withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).revision.willReturn(0)
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { migraineLog }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            Container.healthService.register { healthService }
            Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            Container.summaryWriter.register { MockSummaryWriter() }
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
            Container.hunchStore.register { MockHunchStore() }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(false)
            Container.hunchNotificationPreference.register { hunchPreference }
            Container.insightsClock.register { AnyClock(TestClock()) }
            let units = InsightUnits(
                pressureUnit: .inchesOfMercury,
                temperatureUnit: .fahrenheit,
                locale: Locale(identifier: "en_US"),
                calendar: TrainingSet.gregorianInGMT
            )
            let owners = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                ),
                HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 20.0 * 5 / 9),
                HunchCondition(series: .relativeHumidity, measure: .twentyFourHourChange, direction: .atOrAbove, threshold: 20)
            ])
            let barometer = try Hunch(kinds: .all, conditions: [
                HunchCondition(
                    series: .barometer,
                    measure: .threeHourChange,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 0.1, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            // A hundred days of the weather by the hour, ordinary (1,013 hPa, 15 °C, 50%) but for
            // two stormy spells (1,000 hPa, 0 °C, 85%): the six hours up to the first migraine, 40
            // days ago, and a day and a half ago; the forecast has a third the day after tomorrow.
            // The second migraine, 70 days ago, saw none, and nor did any ordinary day.
            let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
            let first = lastHour - 40 * 86_400
            let starts = [Date(timeIntervalSince1970: first + 1_200), Date(timeIntervalSince1970: lastHour - 70 * 86_400 + 1_200)]
            let entries = starts.map { MigraineEntry(start: $0) }
            let stormy = Set(stride(from: first - 6 * 3_600, through: first, by: 3_600))
                .union(stride(from: lastHour - 36 * 3_600, through: lastHour - 30 * 3_600, by: 3_600))
                .union(stride(from: lastHour + 36 * 3_600, through: lastHour + 38 * 3_600, by: 3_600))
            let place = Coordinate(latitude: 40.7, longitude: -74.0)
            func reading(at time: TimeInterval, source: PressureSource) -> PressureReading {
                let storm = stormy.contains(time)
                return PressureReading(
                    pressure: Measurement(value: storm ? 1_000 : 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: time),
                    source: source,
                    location: place,
                    conditions: WeatherConditions(temperature: Measurement(value: storm ? 0 : 15, unit: .celsius), relativeHumidity: storm ? 85 : 50)
                )
            }
            let history = stride(from: lastHour - 100 * 86_400, to: lastHour, by: 3_600)
                .map { PressureHistoryEntry.reading(reading(at: $0, source: .weather)) }
            let forecast = stride(from: lastHour, through: lastHour + 72 * 3_600, by: 3_600).map { reading(at: $0, source: .forecast) }
            let hours = Date(timeIntervalSince1970: lastHour - 100 * 86_400) ..< now
            let examples = try TrainingSet(entries: history, migraineStarts: [], hours: hours).examples
            let forecastHours = try TrainingSet(
                entries: history,
                migraineStarts: [],
                hours: now.addingTimeInterval(-86_400) ..< now,
                forecast: forecast
            ).forecastHours
            let insights = try [owners, barometer].map { hunch in
                HunchInsight(
                    hunch: hunch,
                    check: try HunchCheck(
                        hunch: hunch,
                        examples: examples,
                        forecastHours: forecastHours,
                        entries: entries,
                        calendar: TrainingSet.gregorianInGMT,
                        now: now
                    )
                )
            }
            let section = HunchesSection(
                shown: .checked(insights, forecastRead: true),
                kinds: .only(PainKind.migraine.category),
                units: units,
                deviceName: "iPhone",
                model: Container.insightsModel(),
                locale: Locale(identifier: "en_US"),
                announcements: Container.announcementService(),
                editing: .constant(.closed),
                removal: .constant(.removed(after: owners.id)),
                alertStep: .constant(.on),
                isOpen: .constant(true)
            )
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 5_000 : 1_000

            let controller = UIHostingController(
                rootView: ScrollView { section.padding(16) }.background(Color.surface)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: CGSize(width: 390, height: height), traits: .init()),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }
}
