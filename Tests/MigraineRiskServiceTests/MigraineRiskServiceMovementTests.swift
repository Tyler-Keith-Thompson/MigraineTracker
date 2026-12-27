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

// The watch's hours of movement in the risk, the store mocked where a test steers what it holds or its
// failure. Everything else the risk reads is as in MigraineRiskServiceHealthTests.
@Suite(.timeLimit(.minutes(3)))
struct MigraineRiskServiceMovementTests {
    // Thirty migraines and movement over the last 40 days, more of it in the hours before each migraine,
    // each hour arriving three minutes after its end: the model learns from it and the risk is read with it,
    // each read reaching 48 hours before its hours, but not the match, which compares the weather alone.
    @Test func theModelLearnsFromTheWatchsMovementAndTheRiskIsReadWithIt() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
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
            let movement = (35 * 24 ..< 75 * 24).map { hour in
                ReceivedMovementHour(
                    hour: MovementHour(
                        start: midnight.addingTimeInterval(Double(hour) * 3_600),
                        recordedSeconds: 3_600,
                        meanMovement: 10 + Double(hour % 60),
                        stillMinutes: hour % 13,
                        isWorn: true
                    ),
                    receivedAt: midnight.addingTimeInterval(Double(hour + 1) * 3_600 + 180)
                )
            }
            let now = midnight.addingTimeInterval((74 * 24 + 9) * 3_600 + 20 * 60)
            let trainedThrough = midnight.addingTimeInterval((73 * 24 + 9) * 3_600)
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
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let movementStore = MockMovementHourStore()
            given(movementStore).revision.willReturn(0)
            given(movementStore).hours(in: .any).willProduce { span in
                DeferredTask { movement.filter { $0.hour.start >= span.start && $0.hour.start < span.end } }.eraseToAnyUnitOfWork()
            }
            Container.movementHourStore.register { movementStore }
            let expectedTrainingSpan = DateInterval(
                start: trainedThrough.addingTimeInterval(-(365 * 24 + 48) * 3_600),
                end: trainedThrough
            )
            let expectedRecentSpan = DateInterval(start: now.addingTimeInterval(-51 * 3_600), end: now.addingTimeInterval(1))
            let entries = readings.map(PressureHistoryEntry.reading)
            let trainingSet = try TrainingSet(
                entries: entries,
                migraineStarts: starts,
                hours: trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough,
                movement: movement,
                log: painLog
            )
            let expected = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 30, loggingStart: starts[0])
            // The history up to now, as the service reads it, so nothing follows the hour.
            let features = try #require(try TrainingSet(
                entries: entries.filter { $0.timestamp <= now },
                migraineStarts: [],
                hours: now.addingTimeInterval(-3 * 3_600) ..< now,
                movement: movement
            ).examples.last?.features.reading(painLog, now: now))
            guard case .bayesianLogisticRegression(let model) = expected else {
                Issue.record("Thirty migraines and 75 days of weather fit no model")
                return
            }
            let risk = model.risk(of: features, migrainesLogged: 30)
            // A migraine every 60 hours leaves no day more than a day from all of them, and 75 days of
            // logging is long enough to say so.
            let expectedRisk = RiskAssessment.risk(risk.matching(.tooCloseTogether))

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(assessment?.assessment(of: PainKind.migraine.category) == expectedRisk)
            #expect(actual?.predictor == expected)
            #expect(features.movement.movementChange != nil)
            verify(movementStore).hours(in: .value(expectedTrainingSpan)).called(.once)
            verify(movementStore).hours(in: .value(expectedRecentSpan)).called(.once)
            verify(movementStore).hours(in: .any).called(.exactly(2))
        }
    }

    // A read that fails for now, as before the device's first unlock, leaves the movement out of the risk
    // and the model fitted without it unkept, so the next risk, in the same hour, fits it again; the alert
    // record is kept all the same.
    @Test func aMovementReadThatFailsIsLeftOutOfTheRiskAndTheModelFittedWithoutItIsNotKept() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            let movementStore = MockMovementHourStore()
            given(movementStore).revision.willReturn(0)
            given(movementStore).hours(in: .any).willProduce { _ in
                DeferredTask { () throws -> [ReceivedMovementHour] in throw MovementHourStoreError.cannotRead }.eraseToAnyUnitOfWork()
            }
            Container.movementHourStore.register { movementStore }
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
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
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
            let withoutMovement = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 30, loggingStart: starts[0])
            // The history up to now, as the service reads it, so nothing follows the hour.
            let features = try #require(try TrainingSet(
                entries: entries.filter { $0.timestamp <= now },
                migraineStarts: [],
                hours: now.addingTimeInterval(-3 * 3_600) ..< now
            ).examples.last?.features.reading(painLog, now: now))
            guard case .bayesianLogisticRegression(let model) = withoutMovement else {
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

            // The fit's read and the recent hours', and both again, as neither the model nor the risk was
            // kept.
            _ = try await sut.assessment().execute()
            verify(movementStore).hours(in: .any).called(.exactly(4))
        }
    }
}
