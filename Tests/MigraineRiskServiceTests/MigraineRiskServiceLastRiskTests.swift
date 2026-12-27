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
import Synchronization
import Testing
import TrainingSetModule
import WatchMovement
import WeatherHistory
@testable import MigraineRiskService

// The last risk worked out, from the service whose forecast never answers, so no risk is worked out in
// full: the clock's sleeps end at once, and with them the wait for the forecast. The model is one kept
// for this hour, as in MigraineRiskServiceForecastTests.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceLastRiskTests {
    @Test func aRiskWorkedOutWithoutTheForecastIsTheLastOneYetIsWorkedOutAgain() async throws {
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
            Container.migraineRiskClock.register { AnyClock(ImmediateClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(20 * 60)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { () async throws -> WeatherForecast in
                    // Never sent: the forecast never answers, until the timeout cancels it.
                    return try await SingleValueSubject<WeatherForecast>().execute()
                }.eraseToAnyUnitOfWork()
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
            let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let kept = StoredMigraineModel(
                predictor: .bayesianLogisticRegression(model),
                trainedThrough: midnight.addingTimeInterval(-24 * 3_600),
                migrainesLogged: 6,
                alert: HighRiskAlert(lastLevel: .low, lastSent: nil)
            )
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce { DeferredTask { [PainKind.migraine.category: kept] }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            let time = Mutex(now)
            given(clock).now.willProduce { time.withLock(\.self) }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let kind = PainKind.migraine.category
            let later = now.addingTimeInterval(10 * 60)

            let sut = Container.migraineRiskService()
            let before = sut.lastRisk(of: kind)
            let first = try await sut.assessment().execute()
            let afterFirst = sut.lastRisk(of: kind)
            time.withLock { $0 = later }
            let second = try await sut.assessment().execute()
            let afterSecond = sut.lastRisk(of: kind)

            #expect(before == nil)
            #expect(afterFirst.map { RiskAssessment.risk($0.risk) } == first.assessment(of: kind))
            #expect(afterFirst?.workedOutAt == now)
            #expect(afterSecond.map { RiskAssessment.risk($0.risk) } == second.assessment(of: kind))
            #expect(afterSecond?.workedOutAt == later)
            #expect(sut.lastRisk(of: PainKind.headache.category) == nil)
            // Nothing it reads changed between the two, and the second still asked for the forecast.
            verify(forecastService).hourlyForecast(at: .any, from: .any).called(.exactly(2))
        }
    }
}
