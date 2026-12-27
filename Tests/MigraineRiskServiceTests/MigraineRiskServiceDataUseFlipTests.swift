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

// A switch flipped while a risk is worked out: the pass reads the calendar and Health once for every
// kind, under the switches as it began, so no model is kept under a value its data wasn't read under.
// The switches are mocks whose answer the test, or the Health read's stub, changes. Every log has
// too little history to fit, so each model asks for more, which is kept like any fit. Times count
// from 2026-12-16 00:00 UTC.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceDataUseFlipTests {
    // The first kind's training read turns Health off before it answers. Neither kind's model is kept,
    // the first's as the switches changed under its read, the second's as it was fitted from the same
    // read; the next risk, its inputs other, reads Health again and keeps both under the new switches.
    @Test func healthTurnedOffDuringTheFirstKindsReadKeepsNeitherKindsModelUntilTheNextRisk() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.movementHourStore.useProduction()
            Container.quietHoursPreference.register {
                let noQuietHours = MockQuietHoursPreference()
                given(noQuietHours).quietHours.willReturn(QuietHours.none)
                return noQuietHours
            }
            let calendarUse = MockCalendarUsePreference()
            given(calendarUse).isOn.willReturn(true)
            Container.calendarUsePreference.register { calendarUse }
            let healthOn = Mutex(true)
            let healthUse = MockHealthUsePreference()
            given(healthUse).isOn.willProduce { healthOn.withLock { $0 } }
            Container.healthUsePreference.register { healthUse }
            let medicationUse = MockMedicationUsePreference()
            given(medicationUse).isOn.willReturn(true)
            Container.medicationUsePreference.register { medicationUse }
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
            // The person turns Health off while it is read; the read answers as it would have.
            given(healthService).healthSamples(in: .any).willProduce { _ in
                DeferredTask {
                    healthOn.withLock { $0 = false }
                    return HealthSamples()
                }.eraseToAnyUnitOfWork()
            }
            Container.healthService.register { healthService }
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.migraineLogStore.useProduction()
            for day in 1 ... 6 {
                let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: start.addingTimeInterval(3_600), kind: .headache)).execute()
            }
            let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let held = Mutex([PainKind.Category: StoredMigraineModel]())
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
            let kinds = [PainKind.migraine.category, PainKind.headache.category]
            let expectedOff = DataUse(calendar: true, health: false, medications: true)

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            let keptDuringFlip = held.withLock { models in kinds.map { models[$0] } }
            _ = try await sut.assessment().execute()
            let keptAfter = held.withLock { models in kinds.map { models[$0] } }

            #expect(keptDuringFlip.map { $0?.predictor == nil } == [true, true])
            #expect(keptAfter.map { $0?.predictor != nil } == [true, true])
            #expect(keptAfter.map { $0?.dataUse } == [expectedOff, expectedOff])
            verify(healthService).healthSamples(in: .any).called(.exactly(2))
        }
    }

    // One kind, Health turned off during its training read and back on once the risk is given: the
    // model, fitted from a read under either value, isn't kept, though the switches end as they began.
    @Test func aModelFittedWhileASwitchWasFlippedAndFlippedBackIsNotKept() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.movementHourStore.useProduction()
            Container.quietHoursPreference.register {
                let noQuietHours = MockQuietHoursPreference()
                given(noQuietHours).quietHours.willReturn(QuietHours.none)
                return noQuietHours
            }
            let calendarUse = MockCalendarUsePreference()
            given(calendarUse).isOn.willReturn(true)
            Container.calendarUsePreference.register { calendarUse }
            let healthOn = Mutex(true)
            let healthUse = MockHealthUsePreference()
            given(healthUse).isOn.willProduce { healthOn.withLock { $0 } }
            Container.healthUsePreference.register { healthUse }
            let medicationUse = MockMedicationUsePreference()
            given(medicationUse).isOn.willReturn(true)
            Container.medicationUsePreference.register { medicationUse }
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
            given(healthService).healthSamples(in: .any).willProduce { _ in
                DeferredTask {
                    healthOn.withLock { $0 = false }
                    return HealthSamples()
                }.eraseToAnyUnitOfWork()
            }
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
            let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let held = Mutex([PainKind.Category: StoredMigraineModel]())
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

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            healthOn.withLock { $0 = true }

            let actual = held.withLock { $0[PainKind.migraine.category] }
            #expect(actual?.predictor == nil)
        }
    }

    // Nothing flipped: the model is kept under the switches as the pass began, each as it stands.
    @Test func aModelFittedWithNoFlipIsKeptUnderTheSwitchesTheRiskBeganWith() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.movementHourStore.useProduction()
            Container.quietHoursPreference.register {
                let noQuietHours = MockQuietHoursPreference()
                given(noQuietHours).quietHours.willReturn(QuietHours.none)
                return noQuietHours
            }
            let calendarUse = MockCalendarUsePreference()
            given(calendarUse).isOn.willReturn(false)
            Container.calendarUsePreference.register { calendarUse }
            let healthUse = MockHealthUsePreference()
            given(healthUse).isOn.willReturn(true)
            Container.healthUsePreference.register { healthUse }
            let medicationUse = MockMedicationUsePreference()
            given(medicationUse).isOn.willReturn(false)
            Container.medicationUsePreference.register { medicationUse }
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
            let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let held = Mutex([PainKind.Category: StoredMigraineModel]())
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
            let expected = DataUse(calendar: false, health: true, medications: false)

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()

            let actual = held.withLock { $0[PainKind.migraine.category] }
            #expect(actual?.predictor != nil)
            #expect(actual?.dataUse == expected)
        }
    }
}
