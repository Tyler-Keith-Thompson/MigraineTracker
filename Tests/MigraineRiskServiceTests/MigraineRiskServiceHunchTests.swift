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

// The notification that a hunch holds, against the real history, log, model store and hunch store in
// memory: a day of hourly weather up to 2026-12-17 00:00 UTC, no entry logged, and one hunch, the
// owner's "29.6 inHg or lower" at sea level. It is 00:20. Each risk is the first `risks()` gives.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceHunchTests {
    // The pressure is under the hunch's threshold now, so one notification goes out in the person's units
    // and the store keeps when.
    @Test func aHunchThatHoldsNowSendsOneNotificationAndKeepsWhenItWent() async throws {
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
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(true)
            Container.hunchNotificationPreference.register { hunchPreference }
            let pressureUnit = MockPressureUnitPreference()
            given(pressureUnit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { pressureUnit }
            let temperatureUnit = MockTemperatureUnitPreference()
            given(temperatureUnit).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperatureUnit }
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
            gregorian.locale = Locale(identifier: "en_US")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.hunchStore.useProduction()
            // A day of hourly weather at 1000 hPa, up to the hour holding now.
            try await Container.pressureHistoryStore().append((0 ... 24).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            // The owner's: the weather's sea-level pressure at 29.6 inHg or lower.
            let hunch = try Hunch(conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            try await Container.hunchStore().keep(hunch).execute()
            let now = Mutex(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expected = LocalNotification(
                identifier: "hunchHolds:" + hunch.id.uuidString,
                title: "Your hunch holds now",
                body: "Pressure 29.6 inHg or lower"
            )
            let expectedKept = [hunch.alertIdentifier: midnight.addingTimeInterval(24 * 3_600 + 20 * 60)]

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actualKept = try await Container.migraineModelStore().hunchAlerts().execute()

            verify(notifications).post(.value(expected)).called(.once)
            #expect(actualKept == expectedKept)
        }
    }

    // The quiet hours hold back a hunch too.
    @Test func inTheQuietHoursAHunchThatHoldsSendsNothing() async throws {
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
            // Quiet all day but 23:59, so now is in the quiet hours.
            let allDay = try QuietHours(start: 0, end: 1_439)
            Container.quietHoursPreference.register {
                let quiet = MockQuietHoursPreference()
                given(quiet).quietHours.willReturn(allDay)
                return quiet
            }
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(true)
            Container.hunchNotificationPreference.register { hunchPreference }
            let pressureUnit = MockPressureUnitPreference()
            given(pressureUnit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { pressureUnit }
            let temperatureUnit = MockTemperatureUnitPreference()
            given(temperatureUnit).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperatureUnit }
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
            gregorian.locale = Locale(identifier: "en_US")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.hunchStore.useProduction()
            // A day of hourly weather at 1000 hPa, up to the hour holding now.
            try await Container.pressureHistoryStore().append((0 ... 24).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            // The owner's: the weather's sea-level pressure at 29.6 inHg or lower.
            let hunch = try Hunch(conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            try await Container.hunchStore().keep(hunch).execute()
            let now = Mutex(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expected = LocalNotification(
                identifier: "hunchHolds:" + hunch.id.uuidString,
                title: "Your hunch holds now",
                body: "Pressure 29.6 inHg or lower"
            )
            let expectedKept: [UUID: Date] = [:]

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actualKept = try await Container.migraineModelStore().hunchAlerts().execute()

            verify(notifications).post(.value(expected)).called(.never)
            #expect(actualKept == expectedKept)
        }
    }

    // The same hunch kept again an hour later: with its threshold moved to 29.7 inHg it is another rule,
    // told of again within the day; kept unchanged, it keeps its day of silence.
    @Test(arguments: [(29.7, 2), (29.6, 1)])
    func aHunchKeptWithOtherConditionsIsToldOfAgainWithinTheDay(thresholdInHg: Double, expected: Int) async throws {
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
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(true)
            Container.hunchNotificationPreference.register { hunchPreference }
            let pressureUnit = MockPressureUnitPreference()
            given(pressureUnit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { pressureUnit }
            let temperatureUnit = MockTemperatureUnitPreference()
            given(temperatureUnit).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperatureUnit }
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
            gregorian.locale = Locale(identifier: "en_US")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.hunchStore.useProduction()
            // A day of hourly weather at 1000 hPa, up to the hour holding now.
            try await Container.pressureHistoryStore().append((0 ... 24).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            // The owner's: the weather's sea-level pressure at 29.6 inHg or lower.
            let hunch = try Hunch(conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            try await Container.hunchStore().keep(hunch).execute()
            let now = Mutex(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let changed = try Hunch(id: hunch.id, kinds: hunch.kinds, conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: thresholdInHg, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])

            let sut = Container.migraineRiskService()
            var first = sut.risks().makeAsyncIterator()
            _ = await first.next()
            try await Container.hunchStore().keep(changed).execute()
            now.withLock { $0 = $0.addingTimeInterval(3_600) }
            var second = sut.risks().makeAsyncIterator()
            _ = await second.next()

            verify(notifications).post(.any).called(.exactly(expected))
        }
    }

    // Once a day at most: the next hour's risk finds it holding still, and sends nothing more.
    @Test func aHunchThatStillHoldsAnHourLaterSendsNoSecondNotification() async throws {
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
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(true)
            Container.hunchNotificationPreference.register { hunchPreference }
            let pressureUnit = MockPressureUnitPreference()
            given(pressureUnit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { pressureUnit }
            let temperatureUnit = MockTemperatureUnitPreference()
            given(temperatureUnit).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperatureUnit }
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
            gregorian.locale = Locale(identifier: "en_US")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.hunchStore.useProduction()
            // A day of hourly weather at 1000 hPa, up to the hour holding now.
            try await Container.pressureHistoryStore().append((0 ... 24).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            // The owner's: the weather's sea-level pressure at 29.6 inHg or lower.
            let hunch = try Hunch(conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            try await Container.hunchStore().keep(hunch).execute()
            let now = Mutex(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var first = sut.risks().makeAsyncIterator()
            _ = await first.next()
            now.withLock { $0 = $0.addingTimeInterval(3_600) }
            var second = sut.risks().makeAsyncIterator()
            _ = await second.next()

            verify(notifications).post(.any).called(.once)
        }
    }

    // A hunch kept within the hour changes what the risk is worked out from, so the next risk, though
    // nothing else changed, finds it holding and tells of it.
    @Test func aHunchKeptWithinTheHourIsToldOfAtTheNextRisk() async throws {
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
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(true)
            Container.hunchNotificationPreference.register { hunchPreference }
            let pressureUnit = MockPressureUnitPreference()
            given(pressureUnit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { pressureUnit }
            let temperatureUnit = MockTemperatureUnitPreference()
            given(temperatureUnit).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperatureUnit }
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
            gregorian.locale = Locale(identifier: "en_US")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.hunchStore.useProduction()
            // A day of hourly weather at 1000 hPa, up to the hour holding now.
            try await Container.pressureHistoryStore().append((0 ... 24).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            // The owner's: the weather's sea-level pressure at 29.6 inHg or lower.
            let hunch = try Hunch(conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            let now = Mutex(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var first = sut.risks().makeAsyncIterator()
            _ = await first.next()
            try await Container.hunchStore().keep(hunch).execute()
            var second = sut.risks().makeAsyncIterator()
            _ = await second.next()

            verify(notifications).post(.any).called(.once)
        }
    }

    // A day after the last, a hunch that holds is told of again; the history reaches the new hour too.
    @Test func aHunchThatStillHoldsADayLaterSendsAgain() async throws {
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
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(true)
            Container.hunchNotificationPreference.register { hunchPreference }
            let pressureUnit = MockPressureUnitPreference()
            given(pressureUnit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { pressureUnit }
            let temperatureUnit = MockTemperatureUnitPreference()
            given(temperatureUnit).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperatureUnit }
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
            gregorian.locale = Locale(identifier: "en_US")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.hunchStore.useProduction()
            // A day of hourly weather at 1000 hPa, up to the hour holding now.
            try await Container.pressureHistoryStore().append((0 ... 24).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            // The owner's: the weather's sea-level pressure at 29.6 inHg or lower.
            let hunch = try Hunch(conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            try await Container.hunchStore().keep(hunch).execute()
            let now = Mutex(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var first = sut.risks().makeAsyncIterator()
            _ = await first.next()
            try await Container.pressureHistoryStore().append((25 ... 48).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            now.withLock { $0 = $0.addingTimeInterval(24 * 3_600) }
            var second = sut.risks().makeAsyncIterator()
            _ = await second.next()

            verify(notifications).post(.any).called(2)
        }
    }

    // Off until the person turns it on: nothing is sent and nothing is kept.
    @Test func withTheHunchNotificationOffAHunchThatHoldsSendsNothing() async throws {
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
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(false)
            Container.hunchNotificationPreference.register { hunchPreference }
            let pressureUnit = MockPressureUnitPreference()
            given(pressureUnit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { pressureUnit }
            let temperatureUnit = MockTemperatureUnitPreference()
            given(temperatureUnit).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperatureUnit }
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
            gregorian.locale = Locale(identifier: "en_US")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.hunchStore.useProduction()
            // A day of hourly weather at 1000 hPa, up to the hour holding now.
            try await Container.pressureHistoryStore().append((0 ... 24).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            // The owner's: the weather's sea-level pressure at 29.6 inHg or lower.
            let hunch = try Hunch(conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            try await Container.hunchStore().keep(hunch).execute()
            let now = Mutex(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actualKept = try await Container.migraineModelStore().hunchAlerts().execute()

            verify(notifications).post(.any).called(.never)
            #expect(actualKept.isEmpty)
        }
    }

    // At 1013 hPa, about 29.91 inHg, the hunch holds at no hour.
    @Test func aHunchThatDoesntHoldSendsNothing() async throws {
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
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(true)
            Container.hunchNotificationPreference.register { hunchPreference }
            let pressureUnit = MockPressureUnitPreference()
            given(pressureUnit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { pressureUnit }
            let temperatureUnit = MockTemperatureUnitPreference()
            given(temperatureUnit).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperatureUnit }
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
            gregorian.locale = Locale(identifier: "en_US")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.hunchStore.useProduction()
            // A day of hourly weather at 1013 hPa, up to the hour holding now.
            try await Container.pressureHistoryStore().append((0 ... 24).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            // The owner's: the weather's sea-level pressure at 29.6 inHg or lower.
            let hunch = try Hunch(conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            try await Container.hunchStore().keep(hunch).execute()
            let now = Mutex(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(notifications).post(.any).called(.never)
        }
    }

    // Not now, but the forecast falls to 995 hPa 6 hours on, within the 12 hours told of: the
    // notification says it holds in the forecast.
    @Test func aHunchThatHoldsInTheForecastSendsOneSayingSo() async throws {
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
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let place = LocationService::Coordinate(latitude: 51.51, longitude: -0.13)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { Optional(place) }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            let forecast = (25 ... 48).map { hour in
                PressureReading(
                    pressure: Measurement(value: hour < 30 ? 1_013 : 995, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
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
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(true)
            Container.hunchNotificationPreference.register { hunchPreference }
            let pressureUnit = MockPressureUnitPreference()
            given(pressureUnit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { pressureUnit }
            let temperatureUnit = MockTemperatureUnitPreference()
            given(temperatureUnit).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperatureUnit }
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
            gregorian.locale = Locale(identifier: "en_US")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.hunchStore.useProduction()
            // A day of hourly weather at 1013 hPa, up to the hour holding now.
            try await Container.pressureHistoryStore().append((0 ... 24).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            // The owner's: the weather's sea-level pressure at 29.6 inHg or lower.
            let hunch = try Hunch(conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            try await Container.hunchStore().keep(hunch).execute()
            let now = Mutex(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expected = LocalNotification(
                identifier: "hunchHolds:" + hunch.id.uuidString,
                title: "Your hunch holds in the forecast",
                body: "Pressure 29.6 inHg or lower"
            )

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(notifications).post(.value(expected)).called(.once)
        }
    }

    // When the last notifications can't be read for now, one may have gone out within the day, so
    // none goes out, though the hunch holds.
    @Test func aHunchAlertRecordThatCantBeReadSendsNothing() async throws {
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
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(false)
            Container.matchNotificationPreference.register { matchPreference }
            let hunchPreference = MockHunchNotificationPreference()
            given(hunchPreference).isOn.willReturn(true)
            Container.hunchNotificationPreference.register { hunchPreference }
            let pressureUnit = MockPressureUnitPreference()
            given(pressureUnit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { pressureUnit }
            let temperatureUnit = MockTemperatureUnitPreference()
            given(temperatureUnit).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperatureUnit }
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
            gregorian.locale = Locale(identifier: "en_US")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let modelStore = MockMigraineModelStore()
            given(modelStore).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(modelStore).models().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(modelStore).hunchAlerts().willProduce {
                DeferredTask { () throws -> [UUID: Date] in throw MigraineModelStoreError.cannotRead }.eraseToAnyUnitOfWork()
            }
            Container.migraineModelStore.register { modelStore }
            Container.hunchStore.useProduction()
            // A day of hourly weather at 1000 hPa, up to the hour holding now.
            try await Container.pressureHistoryStore().append((0 ... 24).map { hour in
                PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }).execute()
            // The owner's: the weather's sea-level pressure at 29.6 inHg or lower.
            let hunch = try Hunch(conditions: [
                HunchCondition(
                    series: .weatherPressure,
                    measure: .level,
                    direction: .atOrBelow,
                    threshold: Measurement(value: 29.6, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
                )
            ])
            try await Container.hunchStore().keep(hunch).execute()
            let now = Mutex(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(notifications).post(.any).called(.never)
            verify(modelStore).keepHunchAlerts(.any).called(.never)
        }
    }
}
