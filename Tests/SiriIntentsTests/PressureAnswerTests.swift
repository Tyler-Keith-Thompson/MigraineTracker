import Afluent
import BarometerService
import Clocks
import DependencyInjection
import Foundation
import HistoryBackfill
import MigraineLog
import Mockable
import PressureHistory
import PressureUnits
import Testing
import WeatherHistory
@testable import SiriIntents

// What the answer reads and in what order, against the real history in memory, with the fill, the
// forecast and the time of day mocked. Now is 2026-12-16 15:30 UTC, 1_797_435_000, so the current hour
// is 1_797_433_200.
@Suite(.timeLimit(.minutes(1)))
struct PressureAnswerTests {
    @Test func withThisHoursWeatherNothingIsFilledAndTheForecastIsReadAtItsPlace() async throws {
        try await withTestContainer {
            let place = Coordinate(latitude: 41.88, longitude: -87.63)
            let hour = Date(timeIntervalSince1970: 1_797_433_200)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_435_000))
            Container.migraineLogClock.register { wallClock }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_014.95, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-10_800),
                    source: .weather,
                    location: place
                ),
                PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: hour, source: .weather, location: place),
                PressureReading(pressure: Measurement(value: 900, unit: .hectopascals), timestamp: hour.addingTimeInterval(60), source: .barometer)
            ]).execute()
            let fill = MockWeatherFill()
            Container.weatherFill.register { fill }
            let forecast = MockWeatherForecastService()
            given(forecast).hourlyForecast(at: .value(place), from: .value(hour)).willProduce { _, _ in
                DeferredTask {
                    WeatherForecast(readings: [PressureReading(
                        pressure: Measurement(value: 1_006.45, unit: .hectopascals), timestamp: hour.addingTimeInterval(23 * 3_600), source: .forecast
                    )])
                }.eraseToAnyUnitOfWork()
            }
            Container.weatherForecastService.register { forecast }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unit }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.pressureAnswer.useProduction()
            Container.currentHourWeather.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let expected = "The pressure is 29.92 inches of mercury and falling, down 0.05 inches of mercury in 3 hours. "
                + "The forecast has it falling 0.20 inches of mercury by 2:00\u{202F}PM tomorrow."

            let actual = try await Container.pressureAnswer().sentence(locale: Locale(identifier: "en_US"), calendar: calendar)

            #expect(actual == expected)
            verify(fill).fill(until: .any).called(.never)
        }
    }

    // The history holds the hour before; the fill stores this one's, which the answer then tells.
    @Test func withoutThisHoursWeatherItIsFilledFirst() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_000)
            let hour = Date(timeIntervalSince1970: 1_797_433_200)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureHistoryStore.useProduction()
            let history = Container.pressureHistoryStore()
            try await history.append([
                PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: hour.addingTimeInterval(-3_600),
                    source: .weather
                )
            ]).execute()
            let fill = MockWeatherFill()
            given(fill).fill(until: .value(now)).willProduce { _ in
                history.append([
                    PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: hour, source: .weather)
                ]).eraseToAnyUnitOfWork().map { WeatherFillResult.filled(hours: 1) }.eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { fill }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            Container.pressureUnitPreference.register { unit }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.pressureAnswer.useProduction()
            Container.currentHourWeather.useProduction()

            let actual = try await Container.pressureAnswer().sentence(locale: Locale(identifier: "en_US"), calendar: .current)

            // No place on the reading, so no forecast is asked for.
            #expect(actual == "The pressure is 1020 hectopascals. There isn't enough weather from the 3 hours before it to tell the trend.")
        }
    }

    @Test func aFillThatFailsLeavesTheAnswerToWhatIsHeldWithItsAgeAndNoForecast() async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_433_200)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_435_000))
            Container.migraineLogClock.register { wallClock }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: hour.addingTimeInterval(-5 * 3_600), source: .weather,
                    location: Coordinate(latitude: 41.88, longitude: -87.63)
                )
            ]).execute()
            let fill = MockWeatherFill()
            given(fill).fill(until: .any).willProduce { _ in
                DeferredTask { throw WeatherHistoryError.transportFailed }.eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { fill }
            let forecast = MockWeatherForecastService()
            Container.weatherForecastService.register { forecast }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            Container.pressureUnitPreference.register { unit }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.pressureAnswer.useProduction()
            Container.currentHourWeather.useProduction()

            let actual = try await Container.pressureAnswer().sentence(locale: Locale(identifier: "en_US"), calendar: .current)

            #expect(actual == "The newest weather is 5 hours old. The pressure was 1013 hectopascals. "
                + "There isn't enough weather from the 3 hours before it to tell the trend.")
            verify(forecast).hourlyForecast(at: .any, from: .any).called(.never)
        }
    }

    // The clock's sleeps end at once, so both limits pass. The fill goes on, as the app shares it.
    @Test func aFillAndAForecastThatTakeTooLongAreLeftOutAndTheFillGoesOn() async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_433_200)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_435_000))
            Container.migraineLogClock.register { wallClock }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: hour.addingTimeInterval(-3_600), source: .weather,
                    location: Coordinate(latitude: 41.88, longitude: -87.63)
                )
            ]).execute()
            let mayEnd = SingleValueSubject<Void>()
            let endedCancelled = SingleValueSubject<Bool>()
            let fill = MockWeatherFill()
            given(fill).fill(until: .any).willProduce { _ in
                DeferredTask {
                    try await mayEnd.execute()
                    try endedCancelled.send(Task.isCancelled)
                    return WeatherFillResult.filled(hours: 1)
                }.eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { fill }
            let never = SingleValueSubject<WeatherForecast>()
            let forecast = MockWeatherForecastService()
            given(forecast).hourlyForecast(at: .any, from: .any).willProduce { _, _ in never.eraseToAnyUnitOfWork() }
            Container.weatherForecastService.register { forecast }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            Container.pressureUnitPreference.register { unit }
            Container.siriIntentsClock.register { AnyClock(ImmediateClock()) }
            Container.pressureAnswer.useProduction()
            Container.currentHourWeather.useProduction()

            let actual = try await Container.pressureAnswer().sentence(locale: Locale(identifier: "en_US"), calendar: .current)
            try mayEnd.send()

            #expect(actual == "The pressure is 1013 hectopascals. There isn't enough weather from the 3 hours before it to tell the trend.")
            #expect(try await endedCancelled.execute() == false)
            verify(forecast).hourlyForecast(at: .any, from: .any).called(.once)
        }
    }

    // Older than a day counts as none, so the barometer's is told, and with neither, that there is none;
    // either with what it takes to get the weather.
    @Test(arguments: [
        (
            true, WeatherFillResult.noLocation,
            "There's no weather from the last day yet. Headfront doesn't know where you are yet, so it can't get the weather. "
                + "The barometer read 988 hectopascals at 3:29\u{202F}PM."
        ),
        (true, .filled(hours: 0), "There's no weather from the last day yet. The barometer read 988 hectopascals at 3:29\u{202F}PM."),
        (
            false, .noLocation,
            "Headfront has no pressure reading from the last day yet. It doesn't know where you are yet, so it can't get the weather."
        ),
        (false, .filled(hours: 0), "Headfront has no pressure reading from the last day yet. Open it while you're online to get one.")
    ])
    func weatherOlderThanADayCountsAsNone(hasBarometer: Bool, result: WeatherFillResult, expected: String) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_000)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureHistoryStore.useProduction()
            let barometer = PressureReading(
                pressure: Measurement(value: 988, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-60),
                source: .barometer
            )
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-86_401),
                    source: .weather
                )
            ] + (hasBarometer ? [barometer] : [])).execute()
            let fill = MockWeatherFill()
            given(fill).fill(until: .any).willProduce { _ in DeferredTask { result }.eraseToAnyUnitOfWork() }
            Container.weatherFill.register { fill }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            Container.pressureUnitPreference.register { unit }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.pressureAnswer.useProduction()
            Container.currentHourWeather.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt

            let actual = try await Container.pressureAnswer().sentence(locale: Locale(identifier: "en_US"), calendar: calendar)

            #expect(actual == expected)
            // The barometer's reading of this hour isn't the weather's.
            verify(fill).fill(until: .any).called(.once)
        }
    }

    // As before the device's first unlock.
    @Test(arguments: [PressureHistoryError.dataKeyUnavailable, .cannotOpenStore, .cannotFetch])
    func aHistoryThatCannotBeReadIsSaidPlainly(error: PressureHistoryError) async throws {
        try await withTestContainer {
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_435_000))
            Container.migraineLogClock.register { wallClock }
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { throw error }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            Container.weatherFill.register { MockWeatherFill() }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.pressureUnitPreference.register { MockPressureUnitPreference() }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.pressureAnswer.useProduction()
            Container.currentHourWeather.useProduction()
            let expected = "Headfront can't read its pressure history right now. If your device has just restarted, unlock it once and ask again."

            let actual = try await Container.pressureAnswer().sentence(locale: Locale(identifier: "en_US"), calendar: .current)

            #expect(actual == expected)
        }
    }

    @Test func aCancelledQuestionThrowsCancellationRatherThanAnswering() async throws {
        try await withTestContainer {
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_435_000))
            Container.migraineLogClock.register { wallClock }
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let filling = SingleValueSubject<Void>()
            let never = SingleValueSubject<WeatherFillResult>()
            let fill = MockWeatherFill()
            given(fill).fill(until: .any).willProduce { _ in
                DeferredTask {
                    try? filling.send()
                    return try await never.execute()
                }.eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { fill }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.pressureUnitPreference.register { MockPressureUnitPreference() }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.pressureAnswer.useProduction()
            Container.currentHourWeather.useProduction()
            let sut = Container.pressureAnswer()

            let asking = Task { try await sut.sentence(locale: Locale(identifier: "en_US"), calendar: .current) }
            try await filling.execute()
            asking.cancel()

            await #expect(throws: CancellationError.self) { try await asking.value }
        }
    }
}
