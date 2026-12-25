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

// Health read with gaps, kinds or doses HealthKit couldn't read: the real history, migraine log and
// model store, kept in memory, with the wall clock, the notifications, the calendar and Health
// mocked. Three migraines over ten days, so the model fits quickly to the pressure alone: whether
// it is kept doesn't turn on which features it weighs. Times count from
// 2026-12-16 00:00 UTC. A read that leaves out what the last partial one left out counts as
// complete, so a gap that never closes costs one fit again.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceHealthGapTests {
    // The same kind fails in every read: the first risk keeps no model, the second takes the gap as
    // how Health stands and keeps the model and the risk, and the third, with nothing changed, is the
    // second given again, with no read.
    @Test func aKindThatFailsTwiceInARowKeepsTheModelTheSecondTimeAndTheThirdRiskReadsNothing() async throws {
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
            let readings = (0 ..< 10 * 24).map(reading)
            let starts = (0 ..< 3).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            let now = midnight.addingTimeInterval((9 * 24 + 9) * 3_600 + 20 * 60)
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let gaps = [HealthSamples(unreadKinds: [.bloodGlucose], medicationDosesUnread: false)]
            let run = Mutex(0)
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 1) }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in
                let samples = run.withLock { gaps[min($0, gaps.count - 1)] }
                return DeferredTask { samples }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expectedReads = 4

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            let afterFirst = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            _ = try await sut.assessment().execute()
            let afterSecond = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            _ = try await sut.assessment().execute()

            #expect(afterFirst?.predictor == nil)
            #expect(afterSecond?.predictor != nil)
            verify(healthService).healthSamples(in: .any).called(.exactly(expectedReads))
        }
    }

    // A gap that moves from one kind to another is a failure for now each time: no model is kept, and
    // each risk reads again.
    @Test func aDifferentKindFailingEachTimeKeepsNoModel() async throws {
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
            let readings = (0 ..< 10 * 24).map(reading)
            let starts = (0 ..< 3).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            let now = midnight.addingTimeInterval((9 * 24 + 9) * 3_600 + 20 * 60)
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let gaps = [
                HealthSamples(unreadKinds: [.bloodGlucose]),
                HealthSamples(unreadKinds: [.steps]),
                HealthSamples(unreadKinds: [.bloodGlucose])
            ]
            let run = Mutex(0)
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 1) }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in
                let samples = run.withLock { gaps[min($0, gaps.count - 1)] }
                return DeferredTask { samples }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expectedReads = 6

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            run.withLock { $0 = 1 }
            _ = try await sut.assessment().execute()
            run.withLock { $0 = 2 }
            _ = try await sut.assessment().execute()
            let actual = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(actual?.predictor == nil)
            verify(healthService).healthSamples(in: .any).called(.exactly(expectedReads))
        }
    }

    // The doses of a medication the person shares couldn't be read: a model fitted without them is not
    // kept, as one fitted without a kind isn't, until a second read leaves them out the same way.
    @Test func medicationDosesHealthKitCannotReadKeepNoModelUntilTheSameGapComesAgain() async throws {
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
            let readings = (0 ..< 10 * 24).map(reading)
            let starts = (0 ..< 3).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            let now = midnight.addingTimeInterval((9 * 24 + 9) * 3_600 + 20 * 60)
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let gaps = [HealthSamples(medicationDosesUnread: true)]
            let run = Mutex(0)
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.shared(count: 1) }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in
                let samples = run.withLock { gaps[min($0, gaps.count - 1)] }
                return DeferredTask { samples }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expectedReads = 4

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            let afterFirst = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            _ = try await sut.assessment().execute()
            let afterSecond = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]

            #expect(afterFirst?.predictor == nil)
            #expect(afterSecond?.predictor != nil)
            verify(healthService).healthSamples(in: .any).called(.exactly(expectedReads))
        }
    }
}
