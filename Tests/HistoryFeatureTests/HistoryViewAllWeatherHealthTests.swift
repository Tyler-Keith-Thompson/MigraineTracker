import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import OptionalFeatures
import PressureHistory
import PressureUnits
import SwiftUI
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import HistoryFeature

// Sleep and heart rate variability under the weather on the chart of all the weather. The clock, the
// place, the weather, the forecast and the migraine are HistoryViewAllWeatherTests'; Health answers what
// each test says. See HealthBandTests for the words.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewAllWeatherHealthTests {
    // At rest each band shows its newest value and when it is from, and the last writes the times. A
    // finger on the sleep at 1:20 PM selects 1:00 PM on all six, each telling VoiceOver the time, its own
    // value first, then the others'; its swipe down steps them all an hour back.
    @Test func sleepAndHeartRateVariabilityStandUnderTheWeatherAndShareItsMoment() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (0 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour), unit: .fahrenheit), relativeHumidity: 50 + Double(hour)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour))
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit),
                            relativeHumidity: 67 + Double(hour % 4)
                        )
                    )
                })
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                // The night of the 14th to the 15th, 11:00 PM to 6:12 AM, and its heart rate variability of 48 ms.
                let midnight = Date(timeIntervalSince1970: 1_797_292_800)
                let samples = HealthSamples([
                    .sleep: [HealthSample(start: midnight.addingTimeInterval(-3_600), end: midnight.addingTimeInterval(22_320), value: 1)],
                    .heartRateVariability: [HealthSample(start: midnight, end: midnight.addingTimeInterval(3_600), value: 48)]
                ])
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { samples }.eraseToAnyUnitOfWork() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                Container.barometerService.register { barometerService }
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let bands = ["pressureBand", "temperatureBand", "humidityBand", "airQualityBand", "sleepBand", "heartRateVariabilityBand"]
                let weatherAtOne = "Weather sea-level pressure 1011 hectopascals. Temperature 62 degrees Fahrenheit. Relative humidity 52 percent. "
                    + "US Air Quality Index 32, good."
                let time = "December 15, 2026, 1:00\u{2009}–\u{2009}2:00\u{202F}PM."
                let sleepAtOne = "Sleep 7 hours 12 minutes, night to December 15."
                let heartAtOne = "Heart rate variability 48 milliseconds, December 15."
                let expectedLabels: [HealthBand.Quantity: [String?]] = [
                    .sleep: ["7\u{00A0}h 12\u{00A0}min", "night to Dec 15"], .heartRateVariability: ["48\u{00A0}ms", "Dec 15"]
                ]
                let expectedAtRest = [
                    "Latest 7 hours 12 minutes, night to December 15. At 7 hours 12 minutes. 1 migraine marked.",
                    "Latest 48 milliseconds, December 15. At 48 milliseconds. 1 migraine marked."
                ]
                var actualLabels: [HealthBand.Quantity: [String?]] = [:]
                var actualTimedWeather: [Bool] = []
                var actualTimedHealth: [Bool] = []
                var actualDomains: Set<ClosedRange<Date>> = []
                var actualAtRest: [String] = []
                var actualHeld: [String] = []
                var actualStarts: [Date?] = []

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The polls below run off the main actor, so they hold the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "sleepBand")
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await sut.inspection.inspect { view in
                        for label in try view.findAll(HealthBandLabel.self).map({ try $0.actualView() }) {
                            actualLabels[label.band.quantity] = [label.value, label.time]
                        }
                        let weather = try view.findAll(WeatherBandChart.self).map { try $0.actualView() }
                        let health = try view.findAll(HealthBandChart.self).map { try $0.actualView() }
                        actualTimedWeather = weather.map(\.showsTimes)
                        actualTimedHealth = health.map(\.showsTimes)
                        actualDomains = Set(weather.map(\.span.domain) + health.map(\.span.domain))
                        actualAtRest = try bands.suffix(2).map { try view.find(viewWithAccessibilityIdentifier: $0).accessibilityValue().string() }
                        let sleep = try #require(health.first)
                        sleep.scrub(.drag(midnight.addingTimeInterval(13 * 3_600 + 1_200)))
                        sleep.scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualHeld = try bands.map { try view.find(viewWithAccessibilityIdentifier: $0).accessibilityValue().string() }
                        try #require(view.findAll(HealthBandChart.self).last).actualView().adjust(.decrement)
                    }
                    try await sut.inspection.inspect { view in
                        actualStarts = try view.findAll(WeatherBandChart.self).map { try $0.actualView().selected?.interval.start }
                            + view.findAll(HealthBandChart.self).map { try $0.actualView().selected?.interval.start }
                    }
                }

                #expect(actualLabels == expectedLabels)
                #expect(actualTimedWeather == [false, false, false, false])
                #expect(actualTimedHealth == [false, true])
                #expect(actualDomains == [now.addingTimeInterval(-7 * 86_400) ... now.addingTimeInterval(3 * 86_400)])
                #expect(actualAtRest == expectedAtRest)
                #expect(actualHeld.first == "\(time) \(weatherAtOne) \(sleepAtOne) \(heartAtOne) No migraine started.")
                #expect(actualHeld.dropFirst(4).first == "\(time) \(sleepAtOne) \(weatherAtOne) \(heartAtOne) No migraine started.")
                #expect(actualHeld.last == "\(time) \(heartAtOne) \(weatherAtOne) \(sleepAtOne) No migraine started.")
                #expect(actualHeld.allSatisfy { $0.contains(sleepAtOne) && $0.contains(heartAtOne) })
                #expect(actualStarts == Array(repeating: midnight.addingTimeInterval(12 * 3_600), count: 6))
            }
        }
    }

    // The weather stands as it is without Health data, and a kind that can't be read leaves the other.
    @Test(arguments: AllWeatherHealthAnswer.allCases) func whatHealthCannotGiveLeavesTheRest(answer: AllWeatherHealthAnswer) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (0 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour), unit: .fahrenheit), relativeHumidity: 50 + Double(hour)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour))
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit),
                            relativeHumidity: 67 + Double(hour % 4)
                        )
                    )
                })
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let ended = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in
                    DeferredTask {
                        defer { try? ended.send() }
                        return try answer.samples()
                    }.eraseToAnyUnitOfWork()
                 }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                Container.barometerService.register { barometerService }
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                var actualBands: [HealthBand.Quantity] = []
                var actualWeather: Int?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The polls below run off the main actor, so they hold the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await ended.execute()
                    if !answer.expectedBands.isEmpty {
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                _ = try view.find(HealthBandChart.self)
                            }) != nil,
                            timeout: .seconds(10)
                        )
                    }
                    for _ in 0 ..< 20 { await Task.yield() }
                    try await sut.inspection.inspect { view in
                        actualBands = try view.findAll(HealthBandChart.self).map { try $0.actualView().band.quantity }
                        actualWeather = view.findAll(WeatherBandChart.self).count
                    }
                }

                #expect(actualBands == answer.expectedBands)
                #expect(actualWeather == 4)
            }
        }
    }

    // Ten seconds on the screen's clock: the read is cancelled, and the weather stands alone.
    @Test func aReadThatTakesOverTenSecondsIsLeftOut() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (0 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour), unit: .fahrenheit), relativeHumidity: 50 + Double(hour)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour))
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit),
                            relativeHumidity: 67 + Double(hour % 4)
                        )
                    )
                })
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                // The night of the 14th to the 15th, 11:00 PM to 6:12 AM, and its heart rate variability of 48 ms.
                let midnight = Date(timeIntervalSince1970: 1_797_292_800)
                let samples = HealthSamples([
                    .sleep: [HealthSample(start: midnight.addingTimeInterval(-3_600), end: midnight.addingTimeInterval(22_320), value: 1)],
                    .heartRateVariability: [HealthSample(start: midnight, end: midnight.addingTimeInterval(3_600), value: 48)]
                ])
                let asked = SingleValueSubject<Void>()
                let answer = SingleValueSubject<Void>()
                let cancelled = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in
                    DeferredTask {
                        try? asked.send()
                        return try await withTaskCancellationHandler {
                            try await answer.execute()
                            return samples
                        } onCancel: {
                            try? cancelled.send()
                        }
                    }.eraseToAnyUnitOfWork()
                 }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                Container.barometerService.register { barometerService }
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let testClock = TestClock()
                Container.historyClock.register { AnyClock(testClock) }
                var actualBefore: Int?
                var actualBands: Int?
                var actualWeather: Int?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The polls below run off the main actor, so they hold the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await asked.execute()
                    try await wait(until: (try? await testClock.checkSuspension()) == nil, timeout: .seconds(10))
                    await testClock.advance(by: .seconds(9))
                    try await sut.inspection.inspect { view in
                        actualBefore = view.findAll(HealthBandChart.self).count
                    }
                    await testClock.advance(by: .seconds(1))
                    try await cancelled.execute()
                    try? answer.send()
                    for _ in 0 ..< 20 { await Task.yield() }
                    try await sut.inspection.inspect { view in
                        actualBands = view.findAll(HealthBandChart.self).count
                        actualWeather = view.findAll(WeatherBandChart.self).count
                    }
                }

                #expect(actualBefore == 0)
                #expect(actualBands == 0)
                #expect(actualWeather == 4)
            }
        }
    }

    // A read a period, from early enough that its first night and day are whole, up to now, and over the
    // whole history from its first weather, at 9:52 AM; none while another chart shows.
    @Test func eachPeriodReadsSleepAndHeartRateVariabilityAloneAndOnlyForThisChart() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (0 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour), unit: .fahrenheit), relativeHumidity: 50 + Double(hour)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour))
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit),
                            relativeHumidity: 67 + Double(hour % 4)
                        )
                    )
                })
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                // The night of the 14th to the 15th, 11:00 PM to 6:12 AM, and its heart rate variability of 48 ms.
                let midnight = Date(timeIntervalSince1970: 1_797_292_800)
                let samples = HealthSamples([
                    .sleep: [HealthSample(start: midnight.addingTimeInterval(-3_600), end: midnight.addingTimeInterval(22_320), value: 1)],
                    .heartRateVariability: [HealthSample(start: midnight, end: midnight.addingTimeInterval(3_600), value: 48)]
                ])
                let reads = Mutex<[DateInterval]>([])
                let kinds = Mutex<Set<HealthDataType>>([])
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { types, interval in
                    kinds.withLock { $0.formUnion(types) }
                    reads.withLock { $0.append(interval) }
                    return DeferredTask { samples }.eraseToAnyUnitOfWork()
                 }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                Container.barometerService.register { barometerService }
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                let expectedReads = [
                    DateInterval(start: midnight.addingTimeInterval(-9 * 86_400), end: now),
                    DateInterval(start: midnight.addingTimeInterval(-3 * 86_400), end: now),
                    DateInterval(start: midnight.addingTimeInterval(-2 * 86_400), end: now)
                ]

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The polls below run off the main actor, so they hold the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "sleepBand")
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    for period in [HistoryPeriod.day, .all] {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: period)
                        }
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                guard try view.find(AllWeatherPanel.self).actualView().charts.period == period else {
                                    throw InspectionError.notSupported("Another period")
                                }
                                _ = try view.find(viewWithAccessibilityIdentifier: "heartRateVariabilityBand")
                            }) != nil,
                            timeout: .seconds(10)
                        )
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Humidity").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.week)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try view.find(ConditionTimelinePanel.self).actualView().period == .week else {
                                throw InspectionError.notSupported("Another period")
                            }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                }

                #expect(reads.withLock { $0 } == expectedReads)
                #expect(kinds.withLock { $0 } == [.sleep, .heartRateVariability])
            }
        }
    }

    // The person turned the app's use of Health off, or Health can't be read now: what was shown before goes.
    @Test(arguments: [AllWeatherHealthAnswer.nothing, .failure])
    func aLaterReadWithoutValuesDropsTheBands(answer: AllWeatherHealthAnswer) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = (0 ... 6).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour), unit: .fahrenheit), relativeHumidity: 50 + Double(hour)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour))
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit),
                            relativeHumidity: 67 + Double(hour % 4)
                        )
                    )
                })
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                // The night of the 14th to the 15th, 11:00 PM to 6:12 AM, and its heart rate variability of 48 ms.
                let midnight = Date(timeIntervalSince1970: 1_797_292_800)
                let samples = HealthSamples([
                    .sleep: [HealthSample(start: midnight.addingTimeInterval(-3_600), end: midnight.addingTimeInterval(22_320), value: 1)],
                    .heartRateVariability: [HealthSample(start: midnight, end: midnight.addingTimeInterval(3_600), value: 48)]
                ])
                let isOn = Mutex(true)
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in
                    DeferredTask { try isOn.withLock { $0 } ? samples : answer.samples() }.eraseToAnyUnitOfWork()
                 }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                Container.barometerService.register { barometerService }
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                var actualWeather: Int?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The polls below run off the main actor, so they hold the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let value = try view.find(viewWithAccessibilityIdentifier: "airQualityBand").accessibilityValue().string()
                            guard value.contains("Then the forecast"), value.contains("marked") else {
                                throw InspectionError.notSupported("Not drawn yet")
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "sleepBand")
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    isOn.withLock { $0 = false }
                    // Away and back, as the week is read again each time it shows.
                    for period in [HistoryPeriod.month, .week] {
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: period)
                        }
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                guard try view.find(AllWeatherPanel.self).actualView().charts.period == period,
                                      view.findAll(HealthBandChart.self).isEmpty
                                else { throw InspectionError.notSupported("The bands before still show") }
                            }) != nil,
                            timeout: .seconds(10)
                        )
                    }
                    try await sut.inspection.inspect { view in
                        actualWeather = view.findAll(WeatherBandChart.self).count
                    }
                }

                #expect(actualWeather == 4)
            }
        }
    }
}

/// What a read of the person's Health answers.
enum AllWeatherHealthAnswer: CaseIterable, Sendable {
    /// No samples: refused, never asked, turned off, or none recorded.
    case nothing
    /// Health can't be read.
    case failure
    /// HealthKit cancelled the read.
    case cancellation
    /// Sleep couldn't be read, and heart rate variability could.
    case sleepUnread

    func samples() throws -> HealthSamples {
        // 1:00 to 2:00 AM on December 15, 2026, UTC.
        let sample = HealthSample(start: Date(timeIntervalSince1970: 1_797_296_400), end: Date(timeIntervalSince1970: 1_797_300_000), value: 48)
        switch self {
        case .nothing: return HealthSamples()
        case .failure: throw HealthServiceError.cannotRead
        case .cancellation: throw CancellationError()
        case .sleepUnread: return HealthSamples([.heartRateVariability: [sample]], unreadKinds: [.sleep])
        }
    }

    var expectedBands: [HealthBand.Quantity] {
        switch self {
        case .nothing, .failure, .cancellation: []
        case .sleepUnread: [.heartRateVariability]
        }
    }
}
