import Afluent
import BarometerService
import CalendarService
import Clocks
import DependencyInjection
import Foundation
import HealthService
import Hunches
import LocationService
import MigraineLog
import MigrainePrediction
import Mockable
import PressureHistory
import PressureUnits
import RiskQuestionModule
import Synchronization
import Testing
import WatchMovement
import WeatherHistory
@testable import MigraineRiskService

// What a high risk sends, against the real history, log and model store in memory: a model that
// calls the 6 hPa fall in the day before 2026-12-17 00:20 GMT high, five migraines logged 16 to 20
// days before (and more where a test says), no place known (so no forecast) unless a test gives one,
// and the person's quiet hours steered.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceQuestionTests {
    // The quiet hours start a minute after now, 00:21.
    @Test func aHighRiskAMinuteBeforeTheQuietHoursAsks() async throws {
        try await withTestContainer {
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            let quietHours = try QuietHours(start: 21, end: 8 * 60)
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
            Container.migraineRiskNotifications.register { notifications }

            let expectedTitle = "Are you having a migraine?"

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(notifications).post(.matching { $0.title == expectedTitle && $0.categoryIdentifier == "riskQuestion" }).called(.once)
        }
    }

    // The quiet hours start at 00:10, ten minutes before now, so nothing goes out and their start,
    // later than the whole hour of now and earlier than now, is kept as the time to ask about, with
    // the night it began at.
    @Test func aHighRiskInTheQuietHoursSendsNothingAndKeepsItsPeak() async throws {
        try await withTestContainer {
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            let quietHours = try QuietHours(start: 10, end: 8 * 60)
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
            Container.migraineRiskNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let risk = await risks.next()?.assessment(of: PainKind.migraine.category)
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]?.alert
            guard case .risk(let expectedRisk) = risk else {
                Issue.record("Expected a risk, got \(String(describing: risk))")
                return
            }
            let expected = HighRiskAlert(
                lastLevel: .high,
                sentThisSpell: false,
                lastMatched: false,
                quietPeak: QuietPeak(
                    hour: midnight.addingTimeInterval(24 * 3_600 + 10 * 60),
                    probability: expectedRisk.probability,
                    quietSince: midnight.addingTimeInterval(24 * 3_600 + 10 * 60)
                )
            )

            #expect(actual == expected)
            verify(notifications).post(.any).called(.never)
        }
    }

    // The person changes the quiet hours to end at 00:20 within the same hour: the inputs tell the
    // two apart, so the second risk is worked out again rather than given from the first, and the
    // night's peak is asked about, at 00:20, when the first quiet hours began.
    @Test func theQuietHoursEndingWithinTheHourWorksTheRiskOutAgainAndAsksAboutTheNight() async throws {
        try await withTestContainer {
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            let quietHours = try QuietHours(start: 20, end: 8 * 60)
            let pickedHours = Mutex(quietHours)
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
                given(preference).quietHours.willProduce { pickedHours.withLock { $0 } }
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
            Container.migraineRiskNotifications.register { notifications }

            let expectedTitle = "Did you have a migraine around 00:20?"

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            let whileQuiet = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]?.alert.quietPeak
            pickedHours.withLock { $0 = (try? QuietHours(start: 22 * 60, end: 20)) ?? .none }
            _ = try await sut.assessment().execute()

            #expect(whileQuiet != nil)
            verify(notifications).post(.matching { $0.title == expectedTitle }).called(.once)
            verify(notifications).post(.any).called(.once)
        }
    }

    @Test func theStandardQuietHoursHoldBackTheQuestionAtTwentyPastMidnight() async throws {
        try await withTestContainer {
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            let quietHours = QuietHours.standard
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
            Container.migraineRiskNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(notifications).post(.any).called(.never)
        }
    }

    // Quiet from 22:00 to 00:20: at 00:20 they have ended, and the peak at 23:00 is asked about once,
    // on the 24-hour clock of en_GB, in place of the question about now.
    @Test func onceTheQuietHoursEndTheNightsPeakIsAskedAboutInThePersonsClock() async throws {
        try await withTestContainer {
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            let quietHours = try QuietHours(start: 22 * 60, end: 20)
            let peakHour = midnight.addingTimeInterval(23 * 3_600)
            let alert = HighRiskAlert(
                lastLevel: .high,
                quietPeak: QuietPeak(hour: peakHour, probability: 0.5, quietSince: midnight.addingTimeInterval(22 * 3_600))
            )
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
            Container.migraineRiskNotifications.register { notifications }

            let expected = try LocalNotification(
                identifier: "riskQuestion:highMigraineRisk",
                title: "Did you have a migraine around 23:00?",
                body: "Answer Yes or No. Each answer helps Headfront learn your pattern.",
                categoryIdentifier: "riskQuestion",
                userInfo: RiskQuestion(kind: PainKind.migraine.category, moment: .overnight(hour: peakHour)).userInfo()
            )
            let expectedRecord = HighRiskAlert(lastLevel: .high, lastSent: now, lastMatched: false)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]?.alert

            #expect(actual == expectedRecord)
            verify(notifications).post(.value(expected)).called(.once)
            verify(notifications).post(.any).called(.once)
        }
    }

    @Test func anEntryLoggedOvernightSkipsTheMorningQuestion() async throws {
        try await withTestContainer {
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            let quietHours = try QuietHours(start: 22 * 60, end: 20)
            let alert = HighRiskAlert(
                lastLevel: .high,
                quietPeak: QuietPeak(
                    hour: midnight.addingTimeInterval(23 * 3_600),
                    probability: 0.5,
                    quietSince: midnight.addingTimeInterval(22 * 3_600)
                )
            )
            let laterEntries = [midnight.addingTimeInterval(23 * 3_600 + 30 * 60)]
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
            Container.migraineRiskNotifications.register { notifications }

            let expectedRecord = HighRiskAlert(lastLevel: .high, lastMatched: false)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]?.alert

            #expect(actual == expectedRecord)
            verify(notifications).post(.any).called(.never)
        }
    }

    // No place known, so no forecast: the high risk asks, and no day-ahead prediction is recorded.
    @Test func aRiskWorkedOutWithoutTheForecastMakesNoPrediction() async throws {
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
            Container.migraineRiskNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]?.alert.predictions

            #expect(actual == DayAheadPredictions())
        }
    }

    // Twenty predictions on ten days, each followed by an entry: the kind has earned warnings, but
    // without the forecast this risk can't warn, so it asks.
    @Test func earnedPredictionsStillAskWithoutTheForecast() async throws {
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
            let laterEntries = (6 ... 10).map { midnight.addingTimeInterval(Double(-$0) * 24 * 3_600) }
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
            Container.migraineRiskNotifications.register { notifications }

            let expectedTitle = "Are you having a migraine?"

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(notifications).post(.matching { $0.title == expectedTitle }).called(.once)
        }
    }

    // With the forecast read, the high risk is a prediction for the day ahead, and a kind whose
    // newest 20 on 10 days were all right warns rather than asks.
    @Test func earnedPredictionsWarnWithTheForecastAndRecordThisHoursPrediction() async throws {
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
            let laterEntries = (6 ... 10).map { midnight.addingTimeInterval(Double(-$0) * 24 * 3_600) }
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
            Container.migraineRiskNotifications.register { notifications }

            let expected = LocalNotification(
                identifier: "highMigraineRisk",
                title: "High migraine risk",
                body: "Your migraine risk is high for the next 24 hours."
            )
            let expectedPredictions = DayAheadPredictions(hours: earned + [midnight.addingTimeInterval(24 * 3_600)])

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]?.alert.predictions

            #expect(actual == expectedPredictions)
            verify(notifications).post(.value(expected)).called(.once)
            verify(notifications).post(.any).called(.once)
        }
    }

    // The kind warned while its newest 20 were right; three wrong since send it back to asking.
    @Test func predictionsBelowNineInTenAsk() async throws {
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
            // Three more, 12, 13 and 14 days before, with no entry in the day after: 17 of the newest 20.
            let wrong = (12 ... 14).map { midnight.addingTimeInterval(Double(-$0) * 24 * 3_600) }
            let alert = HighRiskAlert(predictions: DayAheadPredictions(hours: earned + wrong))
            let laterEntries = (6 ... 10).map { midnight.addingTimeInterval(Double(-$0) * 24 * 3_600) }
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
            Container.migraineRiskNotifications.register { notifications }

            let expectedTitle = "Are you having a migraine?"

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(notifications).post(.matching { $0.title == expectedTitle }).called(.once)
            verify(notifications).post(.any).called(.once)
        }
    }
}
