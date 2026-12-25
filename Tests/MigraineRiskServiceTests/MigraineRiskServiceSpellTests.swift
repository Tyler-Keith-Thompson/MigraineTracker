import Afluent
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
import WatchMovement
import WeatherHistory
@testable import MigraineRiskService

// A spell of high risk and the hours after an entry, against the real history, log and model store in
// memory: a model that calls the 6 hPa fall in the day before 2026-12-17 00:20 GMT high, five
// migraines logged 16 to 20 days before and more where a test says, and no quiet hours.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceSpellTests {
    // Scenario B: the risk turned high at 18:00, 8 hours after an entry, and was held back; at 00:20,
    // 12.5 hours after it and still high, the question goes out.
    @Test func aSpellHeldBackByAnEntryIsAskedAboutOnceTwelveHoursHavePassed() async throws {
        try await withTestContainer {
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            let quietHours = QuietHours.none
            let alert = HighRiskAlert(lastLevel: .high, sentThisSpell: false)
            let laterEntries = [now.addingTimeInterval(-12.5 * 3_600)]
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
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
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
                "featureSet": "pressure",
                "means": [Double](repeating: 0, count: 22),
                "deviations": [Double](repeating: 1, count: 22),
                "varies": [Bool](repeating: true, count: 44),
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

            let expectedTitle = "Are you having a migraine?"

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(notifications).post(.matching { $0.title == expectedTitle && $0.categoryIdentifier == "riskQuestion" }).called(.once)
        }
    }

    // An entry 20 hours before now: the episode is under way, so this hour's high risk is no
    // prediction, and the kind, having earned warnings, still warns, as 12 hours have passed.
    @Test func noPredictionIsRecordedInTheDayAfterAnEntry() async throws {
        try await withTestContainer {
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            let quietHours = QuietHours.none
            // Ten entries on ten days, and a prediction one and two hours before each: 20 on 10 days,
            // all right.
            let entryDays: [Int] = Array(6 ... 10) + Array(16 ... 20)
            let earned: [Date] = entryDays.flatMap { (day: Int) -> [Date] in
                let entry = midnight.addingTimeInterval(Double(-day) * 24 * 3_600)
                return [entry.addingTimeInterval(-3_600), entry.addingTimeInterval(-2 * 3_600)]
            }
            let alert = HighRiskAlert(predictions: DayAheadPredictions(hours: earned))
            let laterEntries = (6 ... 10).map { midnight.addingTimeInterval(Double(-$0) * 24 * 3_600) } + [now.addingTimeInterval(-20 * 3_600)]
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
            let forecast = (1 ... 48).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(24 + hour) * 3_600),
                    source: .forecast
                )
            }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { WeatherForecast(readings: forecast) }.eraseToAnyUnitOfWork()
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
                "featureSet": "pressure",
                "means": [Double](repeating: 0, count: 22),
                "deviations": [Double](repeating: 1, count: 22),
                "varies": [Bool](repeating: true, count: 44),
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

            let expected = LocalNotification(
                identifier: "highMigraineRisk",
                title: "High migraine risk",
                body: "Your migraine risk is high for the next 24 hours."
            )
            let expectedPredictions = DayAheadPredictions(hours: earned)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]?.alert.predictions

            #expect(actual == expectedPredictions)
            verify(notifications).post(.value(expected)).called(.once)
            verify(notifications).post(.any).called(.once)
        }
    }
}
