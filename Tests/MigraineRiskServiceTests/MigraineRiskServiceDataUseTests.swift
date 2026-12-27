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

// The app's own switches for the calendar, the Health data and the medications: off, the risk reads
// none of it through the real services, and a flip works the risk out again, its model fitted again
// under the switches as they stand. Where a test turns a switch, it is the real preference over a
// defaults suite of the test's own, removed when it ends. Times count from 2026-12-16 00:00 UTC.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceDataUseTests {
    // A model fitted for this hour is kept with every switch on, so the first risk is worked out from
    // it as it is. Turning the Health data off gives other inputs, so the risk isn't given again, and
    // the model, fitted under other switches, is fitted again under the switches of now (here with
    // too little history, so it asks for more); turning it back on fits it again under every switch.
    @Test func eachFlipWorksTheRiskOutAgainWithItsModelFittedUnderTheSwitchesOfNow() async throws {
        let suiteName = "MigraineRiskServiceDataUseTests.flips.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.movementHourStore.useProduction()
            Container.quietHoursPreference.register {
                let noQuietHours = MockQuietHoursPreference()
                given(noQuietHours).quietHours.willReturn(QuietHours.none)
                return noQuietHours
            }
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            Container.healthUseDefaults.register { defaults }
            Container.healthUsePreference.useProduction()
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            Container.pressureUnitPreference.register { MockPressureUnitPreference() }
            Container.temperatureUnitPreference.register { MockTemperatureUnitPreference() }
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(20 * 60)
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
            // The store gives back what was kept last, as the real one does, which a write that
            // changes nothing leaves.
            let held = Mutex([PainKind.migraine.category: kept])
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce { DeferredTask { held.withLock { $0 } }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { models in DeferredTask { held.withLock { $0 = models } }.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let health = Container.healthUsePreference()
            let expectedOff = DataUse(calendar: true, health: false, medications: true)

            let sut = Container.migraineRiskService()
            let first = try await sut.assessment().execute()
            let keptFirst = held.withLock { $0[PainKind.migraine.category] }
            health.turnOff()
            let whileOff = try await sut.assessment().execute()
            let keptWhileOff = held.withLock { $0[PainKind.migraine.category] }
            health.turnOn()
            _ = try await sut.assessment().execute()
            let keptBackOn = held.withLock { $0[PainKind.migraine.category] }

            #expect(keptFirst?.dataUse == .allOn)
            #expect(keptFirst?.predictor == kept.predictor)
            #expect(keptWhileOff?.dataUse == expectedOff)
            #expect(keptWhileOff?.predictor != kept.predictor)
            #expect(keptBackOn?.dataUse == .allOn)
            #expect(whileOff != first)
            verify(store).models().called(.exactly(3))
        }
    }

    // Nothing changed but the switch: a risk asked for again with every switch as it was is given
    // again without a read, and one asked for after a flip is worked out again.
    @Test(arguments: ["calendar", "health", "medications"])
    func aFlipOfAnySwitchWorksTheRiskOutAgainWhereNothingElseChanged(switchName: String) async throws {
        let suiteName = "MigraineRiskServiceDataUseTests.inputs.\(switchName).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.movementHourStore.useProduction()
            Container.quietHoursPreference.register {
                let noQuietHours = MockQuietHoursPreference()
                given(noQuietHours).quietHours.willReturn(QuietHours.none)
                return noQuietHours
            }
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            Container.healthUseDefaults.register { defaults }
            Container.healthUsePreference.useProduction()
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            Container.pressureUnitPreference.register { MockPressureUnitPreference() }
            Container.temperatureUnitPreference.register { MockTemperatureUnitPreference() }
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(20 * 60)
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
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(0)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            Container.pressureHistoryStore.register { history }
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce { DeferredTask { [PainKind.Category: StoredMigraineModel]() }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            Container.localNotifications.register { MockLocalNotifications() }
            func flip() {
                switch switchName {
                case "calendar": Container.calendarUsePreference().turnOff()
                case "health": Container.healthUsePreference().turnOff()
                default: Container.medicationUsePreference().turnOff()
                }
            }

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            _ = try await sut.assessment().execute()
            verify(log).entries(in: .any).called(.once)
            flip()
            _ = try await sut.assessment().execute()

            verify(log).entries(in: .any).called(.exactly(2))
        }
    }

    // The real calendar and Health services, each over a store the person shares everything from:
    // with every switch off, the risk, the model's fit and the recent hours included, reads no event,
    // no Health sample and no dose.
    @Test func withEverySwitchOffTheRiskReadsNothingOfTheCalendarHealthOrTheMedications() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.movementHourStore.useProduction()
            Container.quietHoursPreference.register {
                let noQuietHours = MockQuietHoursPreference()
                given(noQuietHours).quietHours.willReturn(QuietHours.none)
                return noQuietHours
            }
            Container.calendarService.useProduction()
            Container.healthService.useProduction()
            let calendarOff = MockCalendarUsePreference()
            given(calendarOff).isOn.willReturn(false)
            Container.calendarUsePreference.register { calendarOff }
            let healthOff = MockHealthUsePreference()
            given(healthOff).isOn.willReturn(false)
            Container.healthUsePreference.register { healthOff }
            let medicationsOff = MockMedicationUsePreference()
            given(medicationsOff).isOn.willReturn(false)
            Container.medicationUsePreference.register { medicationsOff }
            Container.pressureUnitPreference.register { MockPressureUnitPreference() }
            Container.temperatureUnitPreference.register { MockTemperatureUnitPreference() }
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(20 * 60)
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
            let events = MockCalendarEventStore()
            given(events).access.willReturn(.allowed)
            given(events).events(in: .any).willReturn([])
            Container.calendarEventStore.register { events }
            let health = MockHealthStore()
            given(health).isHealthDataAvailable.willReturn(true)
            given(health).featureRequestStatus().willReturn(.unnecessary)
            given(health).featureRequestStatus(of: .any).willReturn(.unnecessary)
            given(health).samples(of: .any, in: .any).willReturn([])
            given(health).medications().willReturn([])
            given(health).medicationDoses(in: .any).willReturn([])
            Container.healthServiceStore.register { health }
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.migraineLogStore.useProduction()
            for day in 1 ... 6 {
                try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(Double(-day) * 24 * 3_600))).execute()
            }
            func reading(at hour: Int) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 5), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour - 8 * 24) * 3_600),
                    source: .weather
                )
            }
            let readings = (0 ..< 9 * 24).map(reading)
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            Container.migraineModelStore.useProduction()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expected = DataUse(calendar: false, health: false, medications: false)

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()

            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]?.dataUse
            #expect(actual == expected)
            verify(events).events(in: .any).called(.never)
            verify(health).samples(of: .any, in: .any).called(.never)
            verify(health).medicationDoses(in: .any).called(.never)
        }
    }
}
