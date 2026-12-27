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

// The medication doses' part in the risk: the real Health service over a mocked Health store, and
// the real history and model store, kept in memory, with the pain log mocked.
// Times count from 2026-12-16 00:00 UTC.
// Fitting a model to thirty migraines takes seconds in a debug build, so the limit, there only to
// end a hang, leaves room for a slower or busier machine.
@Suite(.timeLimit(.minutes(3)))
struct MigraineRiskServiceMedicationTests {
    // A dose from a reminder each morning, one skipped every fifth, and a dose as needed half an hour
    // after each migraine started, of the one medication shared; doses of another the person doesn't
    // share are left out by the service, so the model is the one fitted to the doses taken of it.
    @Test func theModelLearnsFromTheDosesTakenOfTheSharedMedication() async throws {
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
            let shared = MedicationConceptIdentifier("propranolol")
            let rescue = MedicationConceptIdentifier("sumatriptan")
            let notShared = MedicationConceptIdentifier("ibuprofen")
            let mornings = (0 ..< 75).map { (day: Int) -> StoredMedicationDose in
                StoredMedicationDose(
                    medication: shared,
                    date: midnight.addingTimeInterval(Double(day * 24 + 8) * 3_600),
                    logStatus: day % 5 == 4 ? .skipped : .taken,
                    scheduleType: .schedule
                )
            }
            let asNeeded = starts.map { start in
                StoredMedicationDose(medication: rescue, date: start.addingTimeInterval(1_800), logStatus: .taken, scheduleType: .asNeeded)
            }
            let unshared = (0 ..< 75).map { (day: Int) -> StoredMedicationDose in
                StoredMedicationDose(
                    medication: notShared,
                    date: midnight.addingTimeInterval(Double(day * 24 + 20) * 3_600),
                    logStatus: .taken,
                    scheduleType: .asNeeded
                )
            }
            let stored = mornings + asNeeded + unshared
            let store = MockHealthStore()
            given(store)
                .isHealthDataAvailable.willReturn(true)
                .featureRequestStatus().willReturn(.shouldRequest)
                .featureRequestStatus(of: .any).willReturn(.shouldRequest)
                .medications().willReturn([shared, rescue])
                .medicationDoses(in: .any).willProduce { interval in stored.filter { interval.contains($0.date) } }
            Container.healthService.useProduction()
            Container.healthServiceStore.register { store }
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
            let taken = (mornings + asNeeded)
                .filter { $0.logStatus == .taken }
                .map { MedicationDose(date: $0.date, scheduleType: $0.scheduleType) }
            let entries = readings.map(PressureHistoryEntry.reading)
            let withDoses = try TrainingSet(
                entries: entries,
                migraineStarts: starts,
                hours: hours,
                health: HealthSamples(medicationDoses: taken),
                log: painLog
            )
            let withoutDoses = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours, log: painLog)
            let expected = MigrainePredictor(examples: withDoses.examples, migrainesLogged: 30, loggingStart: starts[0])
            let notExpected = MigrainePredictor(examples: withoutDoses.examples, migrainesLogged: 30, loggingStart: starts[0])

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessments = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(actual?.predictor == expected)
            #expect(expected != notExpected)
            #expect(assessments?.assessment(of: PainKind.migraine.category).level != nil)
            verify(store).samples(of: .any, in: .any).called(.never)
        }
    }
}
