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

// Health's part in the risk: the real history and model store, kept in memory, with
// the pain log, the wall clock, the notifications, the calendar and Health mocked.
// Times count from 2026-12-16 00:00 UTC.
// Fitting a model to thirty migraines takes seconds in a debug build, so the limit, there only to
// end a hang, leaves room for a slower or busier machine.
@Suite(.timeLimit(.minutes(3)))
struct MigraineRiskServiceHealthTests {
    // Steps that vary hour by hour and a night's sleep that varies night by night, so a model fitted
    // with them differs from one fitted without them.
    @Test func withHealthSharedTheModelAndTheRiskLearnFromItReadOverEachSpanAndTheLookBack() async throws {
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
            // No place known, so the risk is worked out without a forecast, which isn't asked for.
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
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            func reading(at hour: Int) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50 + Double(hour % 11) * 2)
                )
            }
            let readings = (0 ..< 75 * 24).map(reading)
            let starts = (0 ..< 30).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            // Each entry known from its start, as the log would say of one logged at once.
            let logged = starts.map { MigraineEntry(start: $0) }
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { logged }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let painLog = PainLog(
                entries: starts.map { PainLog.Entry(start: $0, kind: .migraine, isOwnKind: true) },
                ownKind: .migraine,
                loggingStart: starts[0]
            )
            let now = midnight.addingTimeInterval((74 * 24 + 9) * 3_600 + 20 * 60)
            let trainedThrough = midnight.addingTimeInterval((73 * 24 + 9) * 3_600)
            let hours = trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough
            let steps = (0 ..< 75 * 24).map { (hour: Int) -> HealthSample in
                let start = midnight.addingTimeInterval(Double(hour) * 3_600)
                return HealthSample(start: start, end: start.addingTimeInterval(3_600), value: Double(hour % 13) * 150)
            }
            // Asleep from 5 to 8 hours before each 06:00.
            let sleep = (0 ..< 75).map { (day: Int) -> HealthSample in
                let wake = midnight.addingTimeInterval(Double(day * 24 + 6) * 3_600)
                let hoursAsleep = Double(day % 4 + 5)
                return HealthSample(start: wake.addingTimeInterval(-hoursAsleep * 3_600), end: wake, value: 1)
            }
            let samples = HealthSamples([.steps: steps, .sleep: sleep])
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { samples }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let entries = readings.map(PressureHistoryEntry.reading)
            let withHealth = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours, health: samples, log: painLog)
            let withoutHealth = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours, log: painLog)
            let expected = MigrainePredictor(examples: withHealth.examples, migrainesLogged: 30, loggingStart: starts[0])
            let notExpected = MigrainePredictor(examples: withoutHealth.examples, migrainesLogged: 30, loggingStart: starts[0])
            let expectedTrainingSpan = DateInterval(start: hours.lowerBound.addingTimeInterval(-62 * 24 * 3_600), end: hours.upperBound)
            // The risk's own hour reads Health too: the three hours up to now and the look back
            // before them.
            let expectedRecentSpan = DateInterval(start: now.addingTimeInterval(-3 * 3_600 - 62 * 24 * 3_600), end: now.addingTimeInterval(1))
            // The history up to now, as the service reads it, so nothing follows the hour.
            let features = try #require(try TrainingSet(
                entries: entries.filter { $0.timestamp <= now },
                migraineStarts: [],
                hours: now.addingTimeInterval(-3 * 3_600) ..< now,
                health: samples
            ).examples.last?.features.reading(painLog, now: now))
            guard case .bayesianLogisticRegression(let expectedModel) = expected else {
                Issue.record("Thirty migraines and 75 days of weather fit no model")
                return
            }
            // A migraine every 60 hours leaves no day more than a day from all of them, and 75 days of
            // logging is long enough to say so.
            let expectedRisk = RiskAssessment.risk(expectedModel.risk(of: features, migrainesLogged: 30).matching(.tooCloseTogether))

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessments = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(actual?.predictor == expected)
            #expect(expected != notExpected)
            #expect(features.health.steps != nil)
            #expect(assessments?.assessment(of: PainKind.migraine.category) == expectedRisk)
            verify(healthService).healthSamples(in: .value(expectedTrainingSpan)).called(.once)
            verify(healthService).healthSamples(in: .value(expectedRecentSpan)).called(.once)
        }
    }

    // Each kind's model is fitted to the same hours, so Health is read once for them all, and once
    // for the hours the risks are worked out at.
    @Test func everyKindsModelAndRiskShareOneHealthReadEach() async throws {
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
            // No place known, so the risk is worked out without a forecast, which isn't asked for.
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
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let readings = (0 ..< 30 * 24).map { (hour: Int) -> PressureReading in
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            try await Container.pressureHistoryStore().append(readings).execute()
            for index in 0 ..< 5 {
                let start = midnight.addingTimeInterval(Double(index * 100 + 30) * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                let jointPain = MigraineEntry(start: start.addingTimeInterval(20 * 3_600), kind: .jointPain(nil))
                try await Container.migraineLogStore().append(jointPain).execute()
            }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval((29 * 24 + 9) * 3_600))
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expectedKinds = 2

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actualKinds = try await Container.migraineModelStore().models().execute().count

            #expect(actualKinds == expectedKinds)
            verify(healthService).healthSamples(in: .any).called(.exactly(2))
        }
    }

    // A read that fails for now, as before the device's first unlock, leaves Health out of the risk
    // and the model fitted without it unkept, so the next risk fits it again; the alert record is
    // kept all the same.
    @Test func aHealthReadThatFailsIsLeftOutOfTheRiskAndTheModelFittedWithoutItIsNotKept() async throws {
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
            // No place known, so the risk is worked out without a forecast, which isn't asked for.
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
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            func reading(at hour: Int) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50 + Double(hour % 11) * 2)
                )
            }
            let readings = (0 ..< 75 * 24).map(reading)
            let starts = (0 ..< 30).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            // Each entry known from its start, as the log would say of one logged at once.
            let logged = starts.map { MigraineEntry(start: $0) }
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { logged }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let painLog = PainLog(
                entries: starts.map { PainLog.Entry(start: $0, kind: .migraine, isOwnKind: true) },
                ownKind: .migraine,
                loggingStart: starts[0]
            )
            let now = midnight.addingTimeInterval((74 * 24 + 9) * 3_600 + 20 * 60)
            let trainedThrough = midnight.addingTimeInterval((73 * 24 + 9) * 3_600)
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in
                DeferredTask { () throws -> HealthSamples in throw HealthServiceError.cannotRead }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let entries = readings.map(PressureHistoryEntry.reading)
            let trainingSet = try TrainingSet(
                entries: entries,
                migraineStarts: starts,
                hours: trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough,
                log: painLog
            )
            let withoutHealth = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 30, loggingStart: starts[0])
            // The history up to now, as the service reads it, so nothing follows the hour.
            let features = try #require(try TrainingSet(
                entries: entries.filter { $0.timestamp <= now },
                migraineStarts: [],
                hours: now.addingTimeInterval(-3 * 3_600) ..< now
            ).examples.last?.features.reading(painLog, now: now))
            guard case .bayesianLogisticRegression(let model) = withoutHealth else {
                Issue.record("Thirty migraines and 75 days of weather fit no model")
                return
            }
            let risk = model.risk(of: features, migrainesLogged: 30)
            // A migraine every 60 hours leaves no day more than a day from all of them, and 75 days of
            // logging is long enough to say so.
            let expectedRisk = RiskAssessment.risk(risk.matching(.tooCloseTogether))
            let expectedAlert = HighRiskAlert().recording(risk.level, at: now, sent: false).recordingMatch(false, at: now, sent: false)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(assessment?.assessment(of: PainKind.migraine.category) == expectedRisk)
            #expect(actual != nil)
            #expect(actual?.predictor == nil)
            #expect(actual?.alert == expectedAlert)
        }
    }

    // The same hour, so only the model left unkept makes the second risk fit again.
    @Test func onceHealthReadsAgainTheNextRiskFitsTheModelWithItAndKeepsIt() async throws {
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
            // No place known, so the risk is worked out without a forecast, which isn't asked for.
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
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            func reading(at hour: Int) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50 + Double(hour % 11) * 2)
                )
            }
            let readings = (0 ..< 75 * 24).map(reading)
            let starts = (0 ..< 30).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            // Each entry known from its start, as the log would say of one logged at once.
            let logged = starts.map { MigraineEntry(start: $0) }
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { logged }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let painLog = PainLog(
                entries: starts.map { PainLog.Entry(start: $0, kind: .migraine, isOwnKind: true) },
                ownKind: .migraine,
                loggingStart: starts[0]
            )
            let now = midnight.addingTimeInterval((74 * 24 + 9) * 3_600 + 20 * 60)
            let trainedThrough = midnight.addingTimeInterval((73 * 24 + 9) * 3_600)
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let failing = Mutex(true)
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in
                let fails = failing.withLock { $0 }
                return DeferredTask { () throws -> HealthSamples in
                    guard !fails else { throw HealthServiceError.cannotRead }
                    return HealthSamples()
                }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let hours = trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough
            let trainingSet = try TrainingSet(entries: readings.map(PressureHistoryEntry.reading), migraineStarts: starts, hours: hours, log: painLog)
            let expected = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 30, loggingStart: starts[0])
            let trainingSpan = DateInterval(start: hours.lowerBound.addingTimeInterval(-62 * 24 * 3_600), end: hours.upperBound)
            let expectedTrainingReads = 2

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            failing.withLock { $0 = false }
            _ = try await sut.assessment().execute()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(actual?.predictor == expected)
            verify(healthService).healthSamples(in: .value(trainingSpan)).called(.exactly(expectedTrainingReads))
        }
    }

    // A read that left a kind out (HealthKit couldn't read it) counts as a failed one: the model
    // fitted without that kind isn't kept, and the next risk, reading every kind, fits it again.
    @Test func aHealthReadMissingAKindKeepsNoModelAndTheNextWholeReadFitsAndKeepsIt() async throws {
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
            // No place known, so the risk is worked out without a forecast, which isn't asked for.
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
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            func reading(at hour: Int) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50 + Double(hour % 11) * 2)
                )
            }
            let readings = (0 ..< 75 * 24).map(reading)
            let starts = (0 ..< 30).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            // Each entry known from its start, as the log would say of one logged at once.
            let logged = starts.map { MigraineEntry(start: $0) }
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { logged }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let painLog = PainLog(
                entries: starts.map { PainLog.Entry(start: $0, kind: .migraine, isOwnKind: true) },
                ownKind: .migraine,
                loggingStart: starts[0]
            )
            let now = midnight.addingTimeInterval((74 * 24 + 9) * 3_600 + 20 * 60)
            let trainedThrough = midnight.addingTimeInterval((73 * 24 + 9) * 3_600)
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let failing = Mutex(true)
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in
                let fails = failing.withLock { $0 }
                return DeferredTask { () -> HealthSamples in
                    fails ? HealthSamples(unreadKinds: [.bloodGlucose]) : HealthSamples()
                }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let hours = trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough
            let trainingSet = try TrainingSet(entries: readings.map(PressureHistoryEntry.reading), migraineStarts: starts, hours: hours, log: painLog)
            let expected = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 30, loggingStart: starts[0])
            let trainingSpan = DateInterval(start: hours.lowerBound.addingTimeInterval(-62 * 24 * 3_600), end: hours.upperBound)
            let expectedTrainingReads = 2

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            failing.withLock { $0 = false }
            _ = try await sut.assessment().execute()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(actual?.predictor == expected)
            verify(healthService).healthSamples(in: .value(trainingSpan)).called(.exactly(expectedTrainingReads))
        }
    }

    // The fit's Health read fails and the recent hours' read doesn't: the risk is still not given
    // again, as the model was fitted without Health, so the second risk fits it again.
    @Test func aModelFittedWithoutHealthIsFittedAgainThoughTheRecentHoursReadIt() async throws {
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
            // No place known, so the risk is worked out without a forecast, which isn't asked for.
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
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            func reading(at hour: Int) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50 + Double(hour % 11) * 2)
                )
            }
            let readings = (0 ..< 75 * 24).map(reading)
            let starts = (0 ..< 30).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            // Each entry known from its start, as the log would say of one logged at once.
            let logged = starts.map { MigraineEntry(start: $0) }
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { logged }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let painLog = PainLog(
                entries: starts.map { PainLog.Entry(start: $0, kind: .migraine, isOwnKind: true) },
                ownKind: .migraine,
                loggingStart: starts[0]
            )
            let now = midnight.addingTimeInterval((74 * 24 + 9) * 3_600 + 20 * 60)
            let trainedThrough = midnight.addingTimeInterval((73 * 24 + 9) * 3_600)
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let reads = Mutex(0)
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            // The first read is the fit's: only it fails.
            given(healthService).healthSamples(in: .any).willProduce { _ in
                let fails = reads.withLock { count in
                    count += 1
                    return count == 1
                }
                return DeferredTask { () throws -> HealthSamples in
                    guard !fails else { throw HealthServiceError.cannotRead }
                    return HealthSamples()
                }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let hours = trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough
            let trainingSet = try TrainingSet(entries: readings.map(PressureHistoryEntry.reading), migraineStarts: starts, hours: hours, log: painLog)
            let expected = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 30, loggingStart: starts[0])
            let trainingSpan = DateInterval(start: hours.lowerBound.addingTimeInterval(-62 * 24 * 3_600), end: hours.upperBound)
            let expectedTrainingReads = 2

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            _ = try await sut.assessment().execute()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(actual?.predictor == expected)
            verify(healthService).healthSamples(in: .value(trainingSpan)).called(.exactly(expectedTrainingReads))
        }
    }

    // A cancelled read is no failure to leave out: it stops the risk, which fits nothing to keep.
    @Test func aHealthReadCancelledStopsTheRiskAndKeepsNoModel() async throws {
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
            // No place known, so the risk is worked out without a forecast, which isn't asked for.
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
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            func reading(at hour: Int) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50 + Double(hour % 11) * 2)
                )
            }
            let readings = (0 ..< 75 * 24).map(reading)
            let starts = (0 ..< 30).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            let now = midnight.addingTimeInterval((74 * 24 + 9) * 3_600 + 20 * 60)
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in
                DeferredTask { () throws -> HealthSamples in throw CancellationError() }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expected = RiskAssessment.unavailable

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(assessment?.assessment(of: PainKind.migraine.category) == expected)
            #expect(actual?.predictor == nil)
        }
    }

    // The real Health service over a store the person was never asked about and shares no medication
    // with: the risk is worked out as it was without Health, and HealthKit is never asked for a
    // sample or a dose.
    @Test func beforeThePersonIsAskedForHealthNoKindIsReadAndTheRiskWorksAsWithout() async throws {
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
            // No place known, so the risk is worked out without a forecast, which isn't asked for.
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
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.healthService.useProduction()
            let store = MockHealthStore()
            given(store)
                .isHealthDataAvailable.willReturn(true)
                .featureRequestStatus().willReturn(.shouldRequest)
                .featureRequestStatus(of: .any).willReturn(.shouldRequest)
                .samples(of: .any, in: .any).willReturn([])
                .medications().willReturn([])
            Container.healthServiceStore.register { store }
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            func reading(at hour: Int) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50 + Double(hour % 11) * 2)
                )
            }
            let readings = (0 ..< 75 * 24).map(reading)
            let starts = (0 ..< 30).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            // Each entry known from its start, as the log would say of one logged at once.
            let logged = starts.map { MigraineEntry(start: $0) }
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { logged }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let painLog = PainLog(
                entries: starts.map { PainLog.Entry(start: $0, kind: .migraine, isOwnKind: true) },
                ownKind: .migraine,
                loggingStart: starts[0]
            )
            let now = midnight.addingTimeInterval((74 * 24 + 9) * 3_600 + 20 * 60)
            let trainedThrough = midnight.addingTimeInterval((73 * 24 + 9) * 3_600)
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let trainingSet = try TrainingSet(
                entries: readings.map(PressureHistoryEntry.reading),
                migraineStarts: starts,
                hours: trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough,
                log: painLog
            )
            let expected = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 30, loggingStart: starts[0])

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(actual?.predictor == expected)
            #expect(assessment?.assessment(of: PainKind.migraine.category).level != nil)
            verify(store).samples(of: .any, in: .any).called(.never)
            verify(store).medicationDoses(in: .any).called(.never)
        }
    }
}
