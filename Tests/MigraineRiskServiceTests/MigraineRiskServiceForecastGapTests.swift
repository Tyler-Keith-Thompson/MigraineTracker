import Afluent
import AfluentTesting
import BarometerService
import CalendarService
import Clocks
import DependencyInjection
import Foundation
import HealthService
import Hunches
import LocalNotificationsModule
import LocationService
import MigraineLog
import MigrainePrediction
import Mockable
import PressureHistory
import PressureUnits
import Testing
import TrainingSetModule
import WatchMovement
import WeatherHistory
@testable import MigraineRiskService

// The forecast read on from the newest weather reading rather than from now, so the hours between
// them, which the history doesn't hold yet, come from the forecast's past hours. Each risk test keeps
// a model fitted for this hour, every one of its 44 numbers weighed a tenth, so any change in the
// features moves the risk.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceForecastGapTests {
    @Test(arguments: [130, 180])
    func theHoursBetweenAnOlderReadingAndNowAreReadFromTheForecastSoTheLowAheadIsKnown(minutesOld: Int) async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.movementHourStore.useProduction()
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
            Container.quietHoursPreference.register {
                let noQuietHours = MockQuietHoursPreference()
                given(noQuietHours).quietHours.willReturn(QuietHours.none)
                return noQuietHours
            }
            Container.pressureUnitPreference.register { MockPressureUnitPreference() }
            Container.temperatureUnitPreference.register { MockTemperatureUnitPreference() }
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(Double(minutesOld) * 60)
            let hourOfNow = midnight.addingTimeInterval(Double(minutesOld / 60) * 3_600)
            let place = LocationService::Coordinate(latitude: 51.51, longitude: -0.13)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { Optional(place) }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            let forecast = (1 ... 30).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_014 - Double(hour) / 2, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: 10 - Double(hour) / 4, unit: .celsius),
                        relativeHumidity: 60 + Double(hour)
                    )
                )
            }
            let forecastService = MockWeatherForecastService()
            // As the source answers: the hours from the one holding the start asked for.
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, start in
                let firstHour = Date(timeIntervalSince1970: (start.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
                return DeferredTask { WeatherForecast(readings: forecast.filter { $0.timestamp >= firstHour }) }.eraseToAnyUnitOfWork()
            }
            Container.weatherForecastService.register { forecastService }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            Container.hunchNotificationPreference.register {
                let off = MockHunchNotificationPreference()
                given(off).isOn.willReturn(false)
                return off
            }
            Container.hunchStore.register { MockHunchStore() }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.migraineLogStore.useProduction()
            for day in 1 ... 6 {
                try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(Double(-day) * 24 * 3_600))).execute()
            }
            var weights = [Double](repeating: 0.1, count: 45)
            weights[44] = -2
            let model = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "means": [Double](repeating: 0, count: 215),
                "deviations": [Double](repeating: 1, count: 215),
                "varies": (0 ..< 430).map { $0 % 215 < 22 },
                "weights": weights,
                "precision": (0 ..< 45).flatMap { row in (0 ... row).map { $0 == row ? 100.0 : 0 } },
                "usualProbability": 0.1
            ] as [String: Any]))
            // The barometer's reading, five minutes before now, is newer than the weather's, but the
            // forecast goes on from the weather's.
            let readings = [
                PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-5 * 60),
                    source: .barometer
                )
            ]
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let kept = StoredMigraineModel(
                predictor: .bayesianLogisticRegression(model),
                trainedThrough: hourOfNow.addingTimeInterval(-24 * 3_600),
                migrainesLogged: 6,
                alert: HighRiskAlert(lastLevel: .low, lastSent: nil)
            )
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce { DeferredTask { [PainKind.migraine.category: kept] }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let hours = now.addingTimeInterval(-3 * 3_600) ..< now.addingTimeInterval(1)
            let entries = readings.map(PressureHistoryEntry.reading)
            let withinADay = forecast.filter { $0.timestamp <= now.addingTimeInterval(24 * 3_600) }
            let features = try #require(
                try TrainingSet(entries: entries, migraineStarts: [], hours: hours, forecast: withinADay).examples.last?.features
            )
            // The forecast from the hour holding now, as it was read before: the hours behind it are
            // in neither source.
            let fromNow = try #require(try TrainingSet(
                entries: entries,
                migraineStarts: [],
                hours: hours,
                forecast: withinADay.filter { $0.timestamp >= hourOfNow }
            ).examples.last?.features)
            let expected = RiskAssessment.risk(model.risk(of: features, migrainesLogged: 6))
            let expectedStart = midnight

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual?.assessment(of: PainKind.migraine.category) == expected)
            #expect(features.forecast.pressureLow != nil)
            #expect(features.forecast.pressure?.sixHourChange != nil)
            #expect(features.forecast.pressure?.twelveHourChange != nil)
            #expect(features.forecast.pressure?.twentyFourHourChange != nil)
            #expect(fromNow.forecast.pressureLow == nil)
            #expect(model.risk(of: features, migrainesLogged: 6) != model.risk(of: fromNow, migrainesLogged: 6))
            verify(forecastService).hourlyForecast(at: .any, from: .value(expectedStart)).called(.once)
        }
    }

    // The forecast answers with hours behind now alone, 22:00 and 23:00 of the day before: none of
    // them is ahead, so the high risk is no prediction of the day ahead.
    @Test func aForecastOfHoursBehindNowAloneMakesNoPrediction() async throws {
        try await withTestContainer {
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            let quietHours = QuietHours.none
            let alert = HighRiskAlert()
            let laterEntries: [Date] = []
            Container.migraineRiskService.useProduction()
            Container.movementHourStore.useProduction()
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
            Container.quietHoursPreference.register {
                let preference = MockQuietHoursPreference()
                given(preference).quietHours.willReturn(quietHours)
                return preference
            }
            Container.pressureUnitPreference.register { MockPressureUnitPreference() }
            Container.temperatureUnitPreference.register { MockTemperatureUnitPreference() }
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
            let behindNow = [22, 23].map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_015, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast
                )
            }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { WeatherForecast(readings: behindNow) }.eraseToAnyUnitOfWork()
            }
            Container.weatherForecastService.register { forecastService }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            Container.hunchNotificationPreference.register {
                let off = MockHunchNotificationPreference()
                given(off).isOn.willReturn(false)
                return off
            }
            Container.hunchStore.register { MockHunchStore() }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            var weights = [Double](repeating: 0, count: 45)
            weights[5] = -1
            weights[44] = -2
            let precision = (0 ..< 45).flatMap { row in (0 ... row).map { $0 == row ? 100.0 : 0 } }
            let model = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "means": [Double](repeating: 0, count: 215),
                "deviations": [Double](repeating: 1, count: 215),
                "varies": (0 ..< 430).map { $0 % 215 < 22 },
                "weights": weights,
                "precision": precision,
                "usualProbability": 0.1
            ] as [String: Any]))
            for start in (16 ... 20).map({ midnight.addingTimeInterval(Double(-$0) * 24 * 3_600) }) + laterEntries {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            try await Container.migraineModelStore().keep([PainKind.migraine.category: StoredMigraineModel(
                predictor: .bayesianLogisticRegression(model),
                trainedThrough: midnight,
                migrainesLogged: 5 + laterEntries.count,
                alert: alert
            )]).execute()
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]?.alert.predictions

            #expect(actual == DayAheadPredictions())
            verify(forecastService).hourlyForecast(at: .any, from: .any).called(.once)
        }
    }

}
