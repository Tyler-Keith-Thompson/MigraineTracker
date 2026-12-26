import Afluent
import AfluentTesting
import Announcements
import BarometerService
import CalendarService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import Hunches
import MigraineLog
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SummaryWriting
import SwiftUI
import Synchronization
import Testing
import TrainingSetModule
import ViewInspector
import WeatherHistory
@testable import InsightsFeature

// The forecast the hunches' cards read, and the answers that aren't settled. The history holds one
// weather reading, an hour before now's hour (H, 20:00 GMT on Dec 15 less five hours), taken at a
// place, so the forecast is read there; the forecast, when it answers, is at 1,013 hPa but for H + 5
// (Dec 15, 8 PM), at 990, where the hunch (the weather's pressure at 1,000 hPa or lower) holds. The
// log is empty. See InsightsViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InsightsViewHunchForecastTests {
    // The forecast never answers: once ten seconds pass on the insights clock, the card says it isn't
    // available rather than that the hunch isn't in it.
    @Test func aForecastThatDoesntAnswerWithinTenSecondsIsNotAvailable() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                let place = Coordinate(latitude: 40.7, longitude: -74.0)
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
                let weather = PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: lastHour - 3_600),
                    source: .weather,
                    location: place
                )
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask { [PressureHistoryEntry.reading(weather)] }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                let medicationReads = Mutex(0)
                given(healthService).medicationAccess().willProduce {
                    DeferredTask {
                        medicationReads.withLock { $0 += 1 }
                        return MedicationAccess.noneShared
                    }.eraseToAnyUnitOfWork()
                }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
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
                let testClock = TestClock()
                Container.insightsClock.register { AnyClock(testClock) }
                let requested = SingleValueSubject<Void>()
                let answer = SingleValueSubject<WeatherForecast>()
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask {
                        try? requested.send()
                        return try await answer.execute()
                    }.eraseToAnyUnitOfWork()
                }
                Container.weatherForecastService.register { forecastService }
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce { DeferredTask { [hunch] }.eraseToAnyUnitOfWork() }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "Forecast: not available"
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await requested.execute()
                    // Advanced until the card shows, as the timeout's sleep starts after the request does.
                    @Sendable func advancedAndShown() async -> Bool {
                        await testClock.advance(by: .seconds(10))
                        return (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(text: expected)
                        }) != nil
                    }
                    try await wait(until: await advancedAndShown(), timeout: .seconds(5))
                    try await inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
                verify(forecastService).hourlyForecast(at: .value(place), from: .value(now)).called(.once)
            }
        }
    }

    @Test func aForecastThatFailsIsNotAvailable() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                let place = Coordinate(latitude: 40.7, longitude: -74.0)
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
                let weather = PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: lastHour - 3_600),
                    source: .weather,
                    location: place
                )
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask { [PressureHistoryEntry.reading(weather)] }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                let medicationReads = Mutex(0)
                given(healthService).medicationAccess().willProduce {
                    DeferredTask {
                        medicationReads.withLock { $0 += 1 }
                        return MedicationAccess.noneShared
                    }.eraseToAnyUnitOfWork()
                }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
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
                let testClock = TestClock()
                Container.insightsClock.register { AnyClock(testClock) }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask<WeatherForecast> { throw WeatherHistoryError.transportFailed }.eraseToAnyUnitOfWork()
                }
                Container.weatherForecastService.register { forecastService }
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce { DeferredTask { [hunch] }.eraseToAnyUnitOfWork() }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "Forecast: not available"
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(text: expected)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func aForecastThatAnswersSaysWhenTheHunchHoldsNext() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                let place = Coordinate(latitude: 40.7, longitude: -74.0)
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
                let weather = PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: lastHour - 3_600),
                    source: .weather,
                    location: place
                )
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask { [PressureHistoryEntry.reading(weather)] }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                let medicationReads = Mutex(0)
                given(healthService).medicationAccess().willProduce {
                    DeferredTask {
                        medicationReads.withLock { $0 += 1 }
                        return MedicationAccess.noneShared
                    }.eraseToAnyUnitOfWork()
                }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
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
                let testClock = TestClock()
                Container.insightsClock.register { AnyClock(testClock) }
                let forecast = WeatherForecast(readings: (0 ... 24).map { index in
                    PressureReading(
                        pressure: Measurement(value: index == 5 ? 990 : 1_013, unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: lastHour + Double(index) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                Container.weatherForecastService.register { forecastService }
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce { DeferredTask { [hunch] }.eraseToAnyUnitOfWork() }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "Forecast: holds Dec 15, 8\u{202F}PM"
                var actual: String?

                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(text: expected)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
                verify(forecastService).hourlyForecast(at: .value(place), from: .value(now)).called(.once)
            }
        }
    }

    // The hunches can't be read the first time: the insights show, saying so, but the screen made
    // next with nothing else changed reads them again rather than keep the gap until the hour moves.
    @Test func hunchesThatCouldntBeReadAreReadAgainByTheNextScreen() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                let place = Coordinate(latitude: 40.7, longitude: -74.0)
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
                let weather = PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: lastHour - 3_600),
                    source: .weather,
                    location: place
                )
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask { [PressureHistoryEntry.reading(weather)] }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                let medicationReads = Mutex(0)
                given(healthService).medicationAccess().willProduce {
                    DeferredTask {
                        medicationReads.withLock { $0 += 1 }
                        return MedicationAccess.noneShared
                    }.eraseToAnyUnitOfWork()
                }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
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
                let testClock = TestClock()
                Container.insightsClock.register { AnyClock(testClock) }
                let forecast = WeatherForecast(readings: (0 ... 24).map { index in
                    PressureReading(
                        pressure: Measurement(value: index == 5 ? 990 : 1_013, unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: lastHour + Double(index) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                Container.weatherForecastService.register { forecastService }
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let hunchReads = Mutex(0)
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce {
                    DeferredTask {
                        let read = hunchReads.withLock { reads in
                            reads += 1
                            return reads
                        }
                        guard read > 1 else { throw HunchStoreError.cannotOpenStore }
                        return [hunch]
                    }.eraseToAnyUnitOfWork()
                }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let firstShown = "Your hunches can't be shown right now."
                let expected = "Forecast: holds Dec 15, 8\u{202F}PM"
                var actual: String?

                let first = InsightsView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(text: firstShown)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(text: expected)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
                verify(hunchStore).hunches().called(2)
                verify(migraineLog).entries(in: .any).called(2)
            }
        }
    }

    // The forecast fails the first time while there is a hunch to check: the screen made next with
    // nothing else changed reads it again.
    @Test func aForecastThatFailedIsReadAgainByTheNextScreen() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                let place = Coordinate(latitude: 40.7, longitude: -74.0)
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
                let weather = PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: lastHour - 3_600),
                    source: .weather,
                    location: place
                )
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask { [PressureHistoryEntry.reading(weather)] }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                let medicationReads = Mutex(0)
                given(healthService).medicationAccess().willProduce {
                    DeferredTask {
                        medicationReads.withLock { $0 += 1 }
                        return MedicationAccess.noneShared
                    }.eraseToAnyUnitOfWork()
                }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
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
                let testClock = TestClock()
                Container.insightsClock.register { AnyClock(testClock) }
                let forecast = WeatherForecast(readings: (0 ... 24).map { index in
                    PressureReading(
                        pressure: Measurement(value: index == 5 ? 990 : 1_013, unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: lastHour + Double(index) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastReads = Mutex(0)
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask {
                        let read = forecastReads.withLock { reads in
                            reads += 1
                            return reads
                        }
                        guard read > 1 else { throw WeatherHistoryError.unavailable }
                        return forecast
                    }.eraseToAnyUnitOfWork()
                }
                Container.weatherForecastService.register { forecastService }
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce { DeferredTask { [hunch] }.eraseToAnyUnitOfWork() }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let firstShown = "Forecast: not available"
                let expected = "Forecast: holds Dec 15, 8\u{202F}PM"
                var actual: String?

                let first = InsightsView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(text: firstShown)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let sut = InsightsView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(text: expected)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
                verify(forecastService).hourlyForecast(at: .any, from: .any).called(2)
            }
        }
    }

    // Every part read, the hunches and their forecast too: the screen made next shows the answer and
    // reads nothing again.
    @Test func anAnswerWithTheHunchesAndTheirForecastReadIsKept() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let lastHour = (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                let place = Coordinate(latitude: 40.7, longitude: -74.0)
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
                let weather = PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: lastHour - 3_600),
                    source: .weather,
                    location: place
                )
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask { [PressureHistoryEntry.reading(weather)] }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let calendarService = MockCalendarService()
                given(calendarService).access.willReturn(.allowed)
                given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in
                    DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork()
                }
                Container.calendarService.register { calendarService }
                let healthService = MockHealthService()
                given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
                let medicationReads = Mutex(0)
                given(healthService).medicationAccess().willProduce {
                    DeferredTask {
                        medicationReads.withLock { $0 += 1 }
                        return MedicationAccess.noneShared
                    }.eraseToAnyUnitOfWork()
                }
                given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.insightsCalendar.register { TrainingSet.gregorianInGMT }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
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
                let testClock = TestClock()
                Container.insightsClock.register { AnyClock(testClock) }
                let forecast = WeatherForecast(readings: (0 ... 24).map { index in
                    PressureReading(
                        pressure: Measurement(value: index == 5 ? 990 : 1_013, unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: lastHour + Double(index) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                Container.weatherForecastService.register { forecastService }
                let hunch = try Hunch(conditions: [
                    HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
                ])
                let hunchStore = MockHunchStore()
                given(hunchStore).revision.willReturn(1)
                given(hunchStore).hunches().willProduce { DeferredTask { [hunch] }.eraseToAnyUnitOfWork() }
                Container.hunchStore.register { hunchStore }
                let hunchPreference = MockHunchNotificationPreference()
                given(hunchPreference).isOn.willReturn(false)
                Container.hunchNotificationPreference.register { hunchPreference }
                let expected = "Forecast: holds Dec 15, 8\u{202F}PM"
                var actual: String?

                let first = InsightsView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "hunches").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                            }
                            _ = try view.find(text: expected)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let sut = InsightsView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    // The access is the last of the inputs read, so the second screen has compared them.
                    try await wait(until: medicationReads.withLock { $0 } == 2, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "hunches").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actual = try view.find(text: expected).string()
                    }
                }

                #expect(actual == expected)
                verify(hunchStore).hunches().called(.once)
                verify(forecastService).hourlyForecast(at: .any, from: .any).called(.once)
            }
        }
    }
}
