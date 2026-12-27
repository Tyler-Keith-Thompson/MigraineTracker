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
import TrainingSetModule
import WatchMovement
import WeatherHistory
@testable import MigraineRiskService

// The calendar's part in the risk: the real history and model store, kept in memory,
// with the pain log, the wall clock, the notifications and the calendar mocked.
// Times count from 2026-12-16 00:00 UTC.
// Fitting a model to thirty migraines takes seconds in a debug build, so the limit, there only to
// end a hang, leaves room for a slower or busier machine.
@Suite(.timeLimit(.minutes(3)))
struct MigraineRiskServiceCalendarTests {
    // Busy every third day: the load's columns vary, so a model fitted with it differs from one
    // fitted without it.
    @Test func withTheCalendarAllowedTheModelAndTheRiskLearnFromEachDaysLoad() async throws {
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
            let events = (0 ..< 76).filter { $0 % 3 == 0 }.map { day in
                let start = midnight.addingTimeInterval(Double(day * 24 + 9) * 3_600)
                return CalendarEvent(start: start, end: start.addingTimeInterval(6 * 3_600), isAllDay: false)
            }
            let load = CalendarLoad(events: events, covering: DateInterval(start: midnight, duration: 76 * 24 * 3_600), calendar: gmt)
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { load }.eraseToAnyUnitOfWork() }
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
            let withLoad = try TrainingSet(
                entries: readings.map(PressureHistoryEntry.reading),
                migraineStarts: starts,
                hours: hours,
                calendarLoad: load,
                log: painLog
            )
            let withoutLoad = try TrainingSet(entries: readings.map(PressureHistoryEntry.reading), migraineStarts: starts, hours: hours, log: painLog)
            let expected = MigrainePredictor(examples: withLoad.examples, migrainesLogged: 30, loggingStart: starts[0])
            let notExpected = MigrainePredictor(examples: withoutLoad.examples, migrainesLogged: 30, loggingStart: starts[0])
            let expectedTrainingDays = DateInterval(start: hours.lowerBound, end: hours.upperBound.addingTimeInterval(24 * 3_600))
            // The risk's own hour reads the calendar too: the three hours up to now and the day after.
            let expectedRecentDays = DateInterval(start: now.addingTimeInterval(-3 * 3_600), end: now.addingTimeInterval(1 + 24 * 3_600))
            // The history up to now, as the service reads it, so nothing follows the hour.
            let features = try #require(try TrainingSet(
                entries: readings.map(PressureHistoryEntry.reading).filter { $0.timestamp <= now },
                migraineStarts: [],
                hours: now.addingTimeInterval(-3 * 3_600) ..< now,
                calendarLoad: load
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
            #expect(assessments?.assessment(of: PainKind.migraine.category) == expectedRisk)
            verify(calendarService).load(in: .value(expectedTrainingDays), calendar: .value(gmt)).called(.once)
            verify(calendarService).load(in: .value(expectedRecentDays), calendar: .value(gmt)).called(.once)
        }
    }

    // The real calendar service over a store the person refused: the risk is worked out as it was
    // without a calendar, and no event is read.
    @Test func refusingTheCalendarLeavesTheRiskWorkingAndReadsNoEvent() async throws {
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
            Container.calendarService.useProduction()
            let store = MockCalendarEventStore()
            given(store).access.willReturn(.refused)
            Container.calendarEventStore.register { store }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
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
            let risk = assessment?.assessment(of: PainKind.migraine.category)
            #expect(risk?.level != nil)
            verify(store).events(in: .any).called(.never)
        }
    }

    // A person in New York, who flew to London two days ago: the model counts the hours in their
    // time zone with the federal holidays (Christmas, New Year's Day, Martin Luther King Jr. Day and
    // Presidents' Day fall in the 75 days), and the risk's hour sees the trip in the 72 hours before
    // it.
    @Test func inTheUSTheModelCountsInThePersonsTimeZoneWithTheHolidaysAndTheRiskSeesTheTrip() async throws {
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
            gregorian.timeZone = try #require(TimeZone(identifier: "America/New_York"))
            gregorian.locale = Locale(identifier: "en_US")
            let newYork = gregorian
            Container.migraineRiskCalendar.register { newYork }
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let lastHour = 75 * 24 - 1
            func reading(at hour: Int) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    location: hour > lastHour - 48
                        ? BarometerService::Coordinate(latitude: 51.51, longitude: -0.13)
                        : BarometerService::Coordinate(latitude: 40.71, longitude: -74.01),
                    conditions: WeatherConditions(relativeHumidity: 50 + Double(hour % 11) * 2)
                )
            }
            let readings = (0 ... lastHour).map(reading)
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
                hours: hours,
                calendar: newYork,
                holidays: .unitedStatesFederal,
                log: painLog
            )
            let withoutHolidays = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours, calendar: newYork, log: painLog)
            let inGMT = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours, holidays: .unitedStatesFederal, log: painLog)
            let expected = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 30, loggingStart: starts[0])
            // The history up to now, as the service reads it, so nothing follows the hour.
            let features = try #require(try TrainingSet(
                entries: entries.filter { $0.timestamp <= now },
                migraineStarts: [],
                hours: now.addingTimeInterval(-3 * 3_600) ..< now,
                calendar: newYork,
                holidays: .unitedStatesFederal
            ).examples.last?.features.reading(painLog, now: now))
            guard case .bayesianLogisticRegression(let expectedModel) = expected else {
                Issue.record("Thirty migraines and 75 days of weather fit no model")
                return
            }
            // A migraine every 60 hours leaves no day more than a day from all of them, and 75 days of
            // logging is long enough to say so.
            let expectedRisk = RiskAssessment.risk(expectedModel.risk(of: features, migrainesLogged: 30).matching(.tooCloseTogether))
            let expectedShift = 73.88 / 15

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessments = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(actual?.predictor == expected)
            #expect(expected != MigrainePredictor(examples: withoutHolidays.examples, migrainesLogged: 30, loggingStart: starts[0]))
            #expect(expected != MigrainePredictor(examples: inGMT.examples, migrainesLogged: 30, loggingStart: starts[0]))
            #expect(abs((features.travel.timeZoneShiftOverThreeDays ?? 0) - expectedShift) < 1e-9)
            #expect(assessments?.assessment(of: PainKind.migraine.category) == expectedRisk)
        }
    }
}
