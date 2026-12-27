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

// A risk worked out with the forecast or the recent Health data left out, as the read failed or the
// forecast didn't answer in time, isn't given again: the next one reads them again, though nothing it
// is worked out from changed. With no place known it is given again, as nothing can change that but a
// located reading, which changes the history's revision. Each test keeps a model fitted for this hour,
// so the risk is worked out from it as it is and reads the recent hours, the forecast and Health; what
// is worked out is counted by the stored models' reads. The history holds one reading, at midnight,
// 20 minutes before now; the inputs' time zone and region are pinned last.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceLeftOutReadsTests {
    @Test func aRiskWorkedOutWithoutAForecastThatFailedIsWorkedOutAgain() async throws {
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
            let now = midnight.addingTimeInterval(20 * 60)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
            let forecastService = MockWeatherForecastService()
            given(forecastService)
                .hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { () async throws -> WeatherForecast in throw WeatherHistoryError.transportFailed }.eraseToAnyUnitOfWork()
                }
                .hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { WeatherForecast(readings: []) }.eraseToAnyUnitOfWork()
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
            let model = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "means": [Double](repeating: 0, count: 215),
                "deviations": [Double](repeating: 1, count: 215),
                "varies": (0 ..< 430).map { $0 % 215 < 22 },
                "weights": [Double](repeating: 0.1, count: 44) + [-2],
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
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            _ = try await sut.assessment().execute()

            verify(store).models().called(.exactly(2))
            verify(forecastService).hourlyForecast(at: .any, from: .any).called(.exactly(2))
        }
    }

    @Test func aRiskWorkedOutWithoutAForecastThatTimedOutIsWorkedOutAgain() async throws {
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
            let waitClock = TestClock()
            Container.migraineRiskClock.register { AnyClock(waitClock) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(20 * 60)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
            let forecastService = MockWeatherForecastService()
            let forecastAsked = SingleValueSubject<Void>()
            given(forecastService)
                .hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { () async throws -> WeatherForecast in
                        try? forecastAsked.send()
                        // Never sent: the first forecast never answers, until the timeout cancels it.
                        return try await SingleValueSubject<WeatherForecast>().execute()
                    }.eraseToAnyUnitOfWork()
                }
                .hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { WeatherForecast(readings: []) }.eraseToAnyUnitOfWork()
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
            let model = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "means": [Double](repeating: 0, count: 215),
                "deviations": [Double](repeating: 1, count: 215),
                "varies": (0 ..< 430).map { $0 % 215 < 22 },
                "weights": [Double](repeating: 0.1, count: 44) + [-2],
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
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            let first = Task { try await sut.assessment().execute() }
            try await forecastAsked.execute()
            try await wait(until: (try? await waitClock.checkSuspension()) == nil, timeout: .seconds(30))
            await waitClock.advance(by: .seconds(10))
            _ = try await first.value
            _ = try await sut.assessment().execute()

            verify(store).models().called(.exactly(2))
            verify(forecastService).hourlyForecast(at: .any, from: .any).called(.exactly(2))
        }
    }

    @Test func aRiskWorkedOutWithoutRecentHealthThatFailedIsWorkedOutAgain() async throws {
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
            let now = midnight.addingTimeInterval(20 * 60)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { WeatherForecast(readings: []) }.eraseToAnyUnitOfWork()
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
            given(healthService)
                .healthSamples(in: .any).willProduce { _ in
                    DeferredTask { () async throws -> HealthSamples in throw HealthServiceError.cannotRead }.eraseToAnyUnitOfWork()
                }
                .healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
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
            let model = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "means": [Double](repeating: 0, count: 215),
                "deviations": [Double](repeating: 1, count: 215),
                "varies": (0 ..< 430).map { $0 % 215 < 22 },
                "weights": [Double](repeating: 0.1, count: 44) + [-2],
                "precision": (0 ..< 45).flatMap { row in (0 ... row).map { $0 == row ? 100.0 : 0 } },
                "usualProbability": 0.1
            ] as [String: Any]))
            let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            // Fitted for this hour, so no fit reads Health: the one read each risk is the recent hours'.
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
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            _ = try await sut.assessment().execute()

            verify(store).models().called(.exactly(2))
            verify(healthService).healthSamples(in: .any).called(.exactly(2))
        }
    }

    // No place known: the forecast is left out, and the risk given again, as only a located reading,
    // which changes the history's revision, could let the forecast be read.
    @Test func aRiskWorkedOutWithNoPlaceKnownIsGivenAgainWithoutReadingAgain() async throws {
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
            let now = midnight.addingTimeInterval(20 * 60)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            let forecastService = MockWeatherForecastService()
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
            let model = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "means": [Double](repeating: 0, count: 215),
                "deviations": [Double](repeating: 1, count: 215),
                "varies": (0 ..< 430).map { $0 % 215 < 22 },
                "weights": [Double](repeating: 0.1, count: 44) + [-2],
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
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            let expected = try await sut.assessment().execute()
            let actual = try await sut.assessment().execute()

            #expect(actual == expected)
            verify(store).models().called(.once)
            verify(lastPlace).lastKnownLocation().called(.once)
        }
    }

    // The time zone and the region are read as they stand, so the autoupdating calendar's inputs
    // equal those of a fixed calendar of the zone and region the device has now, and a move to another
    // zone or region gives other inputs.
    @Test func theInputsOfTheAutoupdatingCalendarAreTheTimeZoneAndRegionItStandsForNow() throws {
        var fixed = Calendar(identifier: .gregorian)
        fixed.timeZone = try #require(TimeZone(identifier: TimeZone.current.identifier))
        fixed.locale = Locale(identifier: Locale.current.identifier)
        let hour = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = RiskInputs(
            logRevision: 1,
            historyRevision: 2,
            hour: hour,
            calendar: fixed,
            calendarAccess: .allowed,
            healthAccess: .requested,
            medicationAccess: .noneShared,
            dataUse: .allOn,
            tellsOfMatches: false
        )

        let actual = RiskInputs(
            logRevision: 1,
            historyRevision: 2,
            hour: hour,
            calendar: .autoupdatingCurrent,
            calendarAccess: .allowed,
            healthAccess: .requested,
            medicationAccess: .noneShared,
            dataUse: .allOn,
            tellsOfMatches: false
        )

        #expect(actual == expected)
    }

    /// What a move changes of the calendar the risk is worked out in.
    enum Move: CaseIterable {
        case timeZone, region
    }

    @Test(arguments: Move.allCases)
    func aMoveToAnotherTimeZoneOrRegionGivesOtherInputs(move: Move) throws {
        var before = Calendar(identifier: .gregorian)
        before.timeZone = .gmt
        before.locale = Locale(identifier: "en_GB")
        var after = before
        switch move {
        case .timeZone: after.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        case .region: after.locale = Locale(identifier: "en_US")
        }
        let hour = Date(timeIntervalSince1970: 1_797_379_200)
        let earlier = RiskInputs(
            logRevision: 1,
            historyRevision: 2,
            hour: hour,
            calendar: before,
            calendarAccess: .allowed,
            healthAccess: .requested,
            medicationAccess: .noneShared,
            dataUse: .allOn,
            tellsOfMatches: false
        )

        let actual = RiskInputs(
            logRevision: 1,
            historyRevision: 2,
            hour: hour,
            calendar: after,
            calendarAccess: .allowed,
            healthAccess: .requested,
            medicationAccess: .noneShared,
            dataUse: .allOn,
            tellsOfMatches: false
        )

        #expect(actual != earlier)
    }
}
