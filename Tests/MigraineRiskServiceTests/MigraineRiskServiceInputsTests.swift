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

// A risk asked for again before anything it is worked out from changed is the last one given again,
// with nothing read; a change of any of those works it out again. What is worked out is counted by
// the stored models' reads, one for each risk worked out whatever it comes to. The history is mocked
// so its revision can be steered; the log is the real one, kept in memory. Times count from
// 2026-12-16 00:00 UTC; the risk is asked for 20 minutes past it.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceInputsTests {
    @Test func aRiskAskedForAgainWithNothingChangedIsTheLastOneGivenWithoutReadingAgain() async throws {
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
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            for day in 1 ... 6 {
                try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(Double(-day) * 24 * 3_600))).execute()
            }
            let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce { DeferredTask { [PainKind.Category: StoredMigraineModel]() }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.localNotifications.register { MockLocalNotifications() }

            let sut = Container.migraineRiskService()
            let expected = try await sut.assessment().execute()
            let actual = try await sut.assessment().execute()

            #expect(actual == expected)
            verify(store).models().called(.once)
            verify(history).entries(in: .any).called(.once)
        }
    }

    /// Each of what a risk is worked out from, changed between two risks.
    enum Change: CaseIterable {
        case historyRevision, entryLogged, hour, calendarAccess, healthAccess, medicationAccess, matchNotifications, movementArrived
    }

    @Test(arguments: Change.allCases)
    func aChangeOfAnythingTheRiskIsWorkedOutFromWorksItOutAgain(change: Change) async throws {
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
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce { DeferredTask { LocationService::Coordinate?.none }.eraseToAnyUnitOfWork() }
            Container.locationService.register { lastPlace }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let matchesOn = Mutex(false)
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willProduce { matchesOn.withLock { $0 } }
            Container.matchNotificationPreference.register { matchPreference }
            Container.hunchNotificationPreference.register {
                let off = MockHunchNotificationPreference()
                given(off).isOn.willReturn(false)
                return off
            }
            Container.hunchStore.register { MockHunchStore() }
            let calendarAccess = Mutex(CalendarAccess.notDetermined)
            let calendarService = MockCalendarService()
            given(calendarService).access.willProduce { calendarAccess.withLock { $0 } }
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthAccess = Mutex(HealthFeatureAccess.notRequested)
            let medicationAccess = Mutex(MedicationAccess.noneShared)
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { healthAccess.withLock { $0 } }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { medicationAccess.withLock { $0 } }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            for day in 1 ... 6 {
                try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(Double(-day) * 24 * 3_600))).execute()
            }
            let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
            let historyRevision = Mutex(0)
            let history = MockPressureHistoryStore()
            given(history).revision.willProduce { historyRevision.withLock { $0 } }
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce { DeferredTask { [PainKind.Category: StoredMigraineModel]() }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let now = Mutex(midnight.addingTimeInterval(20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            Container.localNotifications.register { MockLocalNotifications() }

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            switch change {
            case .historyRevision:
                historyRevision.withLock { $0 += 1 }
            case .entryLogged:
                try await Container.migraineLogStore().append(MigraineEntry(start: midnight)).execute()
            case .hour:
                now.withLock { $0 = midnight.addingTimeInterval(3_600 + 20 * 60) }
            case .calendarAccess:
                calendarAccess.withLock { $0 = .allowed }
            case .healthAccess:
                healthAccess.withLock { $0 = .requested }
            case .medicationAccess:
                medicationAccess.withLock { $0 = .shared(count: 2) }
            case .matchNotifications:
                matchesOn.withLock { $0 = true }
            case .movementArrived:
                let hour = MovementHour(
                    start: midnight.addingTimeInterval(-3_600),
                    recordedSeconds: 3_600,
                    meanMovement: 20,
                    stillMinutes: 5,
                    isWorn: true
                )
                try await Container.movementHourStore().keep([ReceivedMovementHour(hour: hour, receivedAt: midnight)]).execute()
            }
            _ = try await sut.assessment().execute()

            verify(store).models().called(.exactly(2))
        }
    }

    // A risk whose history couldn't be read is unavailable, and the next is worked out again rather
    // than given the unavailable one.
    @Test func aRiskThatFailedInPartIsWorkedOutAgainThoughNothingChanged() async throws {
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
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            for day in 1 ... 6 {
                try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(Double(-day) * 24 * 3_600))).execute()
            }
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce { DeferredTask { [PainKind.Category: StoredMigraineModel]() }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.localNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessments<PainKind.Category>.assessed([PainKind.migraine.category: .unavailable])

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            let actual = try await sut.assessment().execute()

            #expect(actual == expected)
            verify(store).models().called(.exactly(2))
        }
    }
}
