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
import Synchronization
import Testing
import TrainingSetModule
import WatchMovement
import WeatherHistory
@testable import MigraineRiskService

// The match the risk carries, and its notification, against the real history, log and model store
// in memory. Thirty days of hourly weather at about 1015 hPa, moved by a little of two waves so
// ordinary days differ, and a front on days 10 and 20 (each a migraine at 10:00): the pressure falls
// 7.2 hPa over the 12 hours to 10:00, 4.8 more over the 12 after, then climbs back over a day. It is
// 10:20 on day 30. Where the weather around now matches, the same front's first half is in the
// history up to 10:00 and its second half in the forecast after; where it doesn't, both are as
// ordinary as any day.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceMatchTests {
    // Now's window holds the same front as both episodes', and no ordinary day comes as close, so
    // both match, the pressure's changes driving it.
    @Test func theRiskCarriesAMatchWithBothEpisodesWhenTheFrontAroundNowIsTheirs() async throws {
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
            let dayZero = Date(timeIntervalSince1970: 1_797_379_200 - 30 * 24 * 3_600)
            let now = dayZero.addingTimeInterval(Double(30 * 24 + 10) * 3_600 + 20 * 60)
            func pressure(at hour: Int) -> Double {
                let waves = 0.8 * sin(Double(hour) * 0.9) + 0.5 * cos(Double(hour) * 0.37)
                let front = [10, 20, 30].map { (day: Int) -> Double in
                    let since = Double(hour - (day * 24 + 10))
                    switch since {
                    case -12 ... 0: return -(since + 12) * 0.6
                    case 0 ... 12: return -7.2 - since * 0.4
                    case 12 ... 24: return -12 + (since - 12)
                    default: return 0
                    }
                }.reduce(0, +)
                return 1_015 + waves + front
            }
            let history = (0 ... 30 * 24 + 10).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let forecast = (30 * 24 + 11 ... 30 * 24 + 34).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast
                )
            }
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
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
            try await Container.pressureHistoryStore().append(history).execute()
            let starts = [10, 20].map { day in dayZero.addingTimeInterval(Double(day * 24 + 10) * 3_600) }
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: nil,
                    trainedThrough: .distantPast,
                    migrainesLogged: 2,
                    alert: HighRiskAlert()
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            let actualKept = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            guard case .risk(let actual)? = assessment?.assessment(of: PainKind.migraine.category) else {
                Issue.record("No risk was worked out")
                return
            }

            let expectedStarts = Set(starts)
            let actualStarts = Set(actual.match.matches.map(\.start))
            let actualDrivers = if case .compared(let comparison) = actual.match { comparison.drivers } else { [WindowFeature]() }

            #expect(actualStarts == expectedStarts)
            #expect(!actualDrivers.isEmpty)
            #expect(actualDrivers.allSatisfy { $0.rawValue.hasPrefix("pressure") })
            // The match's alert is off, so the record says no match.
            #expect(actualKept?.alert.lastMatched == false)
        }
    }

    // Now's window is as ordinary as any day's, so both episodes are compared and neither matches.
    @Test func anOrdinaryDayAroundNowComparesBothEpisodesAndMatchesNeither() async throws {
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
            let dayZero = Date(timeIntervalSince1970: 1_797_379_200 - 30 * 24 * 3_600)
            let now = dayZero.addingTimeInterval(Double(30 * 24 + 10) * 3_600 + 20 * 60)
            func pressure(at hour: Int) -> Double {
                let waves = 0.8 * sin(Double(hour) * 0.9) + 0.5 * cos(Double(hour) * 0.37)
                let front = [10, 20].map { (day: Int) -> Double in
                    let since = Double(hour - (day * 24 + 10))
                    switch since {
                    case -12 ... 0: return -(since + 12) * 0.6
                    case 0 ... 12: return -7.2 - since * 0.4
                    case 12 ... 24: return -12 + (since - 12)
                    default: return 0
                    }
                }.reduce(0, +)
                return 1_015 + waves + front
            }
            let history = (0 ... 30 * 24 + 10).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let forecast = (30 * 24 + 11 ... 30 * 24 + 34).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast
                )
            }
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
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
            try await Container.pressureHistoryStore().append(history).execute()
            let starts = [10, 20].map { day in dayZero.addingTimeInterval(Double(day * 24 + 10) * 3_600) }
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: nil,
                    trainedThrough: .distantPast,
                    migrainesLogged: 2,
                    alert: HighRiskAlert()
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            guard case .risk(let actual)? = assessment?.assessment(of: PainKind.migraine.category) else {
                Issue.record("No risk was worked out")
                return
            }

            let expectedCompared = 2
            let actualCompared = if case .compared(let comparison) = actual.match { comparison.episodes.count } else { 0 }

            #expect(actualCompared == expectedCompared)
            #expect(actual.match.matches.isEmpty)
        }
    }

    // Off by default: a match the person didn't ask to hear of sends nothing, and the record says no
    // match, so turning it on later tells of one.
    @Test func withTheMatchNotificationOffAMatchSendsNone() async throws {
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
            let dayZero = Date(timeIntervalSince1970: 1_797_379_200 - 30 * 24 * 3_600)
            let now = dayZero.addingTimeInterval(Double(30 * 24 + 10) * 3_600 + 20 * 60)
            func pressure(at hour: Int) -> Double {
                let waves = 0.8 * sin(Double(hour) * 0.9) + 0.5 * cos(Double(hour) * 0.37)
                let front = [10, 20, 30].map { (day: Int) -> Double in
                    let since = Double(hour - (day * 24 + 10))
                    switch since {
                    case -12 ... 0: return -(since + 12) * 0.6
                    case 0 ... 12: return -7.2 - since * 0.4
                    case 12 ... 24: return -12 + (since - 12)
                    default: return 0
                    }
                }.reduce(0, +)
                return 1_015 + waves + front
            }
            let history = (0 ... 30 * 24 + 10).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let forecast = (30 * 24 + 11 ... 30 * 24 + 34).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast
                )
            }
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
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
            try await Container.pressureHistoryStore().append(history).execute()
            let starts = [10, 20].map { day in dayZero.addingTimeInterval(Double(day * 24 + 10) * 3_600) }
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: nil,
                    trainedThrough: .distantPast,
                    migrainesLogged: 2,
                    alert: HighRiskAlert()
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let matchNotification = LocalNotification.forecastMatch(of: PainKind.migraine.category)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            let actualKept = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            guard case .risk(let actual)? = assessment?.assessment(of: PainKind.migraine.category) else {
                Issue.record("No risk was worked out")
                return
            }

            #expect(!actual.match.matches.isEmpty)
            #expect(actualKept?.alert.lastMatched == false)
            verify(notifications).post(.value(matchNotification)).called(.never)
        }
    }

    // On, a match that wasn't one at the last risk sends one notification, recorded with its time.
    @Test func withTheMatchNotificationOnAMatchSendsOneAndRecordsIt() async throws {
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
            let dayZero = Date(timeIntervalSince1970: 1_797_379_200 - 30 * 24 * 3_600)
            let now = dayZero.addingTimeInterval(Double(30 * 24 + 10) * 3_600 + 20 * 60)
            func pressure(at hour: Int) -> Double {
                let waves = 0.8 * sin(Double(hour) * 0.9) + 0.5 * cos(Double(hour) * 0.37)
                let front = [10, 20, 30].map { (day: Int) -> Double in
                    let since = Double(hour - (day * 24 + 10))
                    switch since {
                    case -12 ... 0: return -(since + 12) * 0.6
                    case 0 ... 12: return -7.2 - since * 0.4
                    case 12 ... 24: return -12 + (since - 12)
                    default: return 0
                    }
                }.reduce(0, +)
                return 1_015 + waves + front
            }
            let history = (0 ... 30 * 24 + 10).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let forecast = (30 * 24 + 11 ... 30 * 24 + 34).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast
                )
            }
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { WeatherForecast(readings: forecast) }.eraseToAnyUnitOfWork()
            }
            Container.weatherForecastService.register { forecastService }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(true)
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
            try await Container.pressureHistoryStore().append(history).execute()
            let starts = [10, 20].map { day in dayZero.addingTimeInterval(Double(day * 24 + 10) * 3_600) }
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: nil,
                    trainedThrough: .distantPast,
                    migrainesLogged: 2,
                    alert: HighRiskAlert()
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let matchNotification = LocalNotification.forecastMatch(of: PainKind.migraine.category)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            let actualKept = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            guard case .risk(let actual)? = assessment?.assessment(of: PainKind.migraine.category) else {
                Issue.record("No risk was worked out")
                return
            }

            let expectedSent = now

            #expect(!actual.match.matches.isEmpty)
            #expect(actualKept?.alert.lastMatched == true)
            #expect(actualKept?.alert.lastMatchSent == expectedSent)
            verify(notifications).post(.value(matchNotification)).called(.once)
        }
    }

    // The quiet hours hold the match back, and leave its record as it was, so it is told of once they end.
    @Test func inTheQuietHoursAMatchSendsNoneAndRecordsNothing() async throws {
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
            Container.pressureUnitPreference.register { MockPressureUnitPreference() }
            Container.temperatureUnitPreference.register { MockTemperatureUnitPreference() }
            Container.migraineRiskClock.register { AnyClock(TestClock()) }
            let dayZero = Date(timeIntervalSince1970: 1_797_379_200 - 30 * 24 * 3_600)
            let now = dayZero.addingTimeInterval(Double(30 * 24 + 10) * 3_600 + 20 * 60)
            func pressure(at hour: Int) -> Double {
                let waves = 0.8 * sin(Double(hour) * 0.9) + 0.5 * cos(Double(hour) * 0.37)
                let front = [10, 20, 30].map { (day: Int) -> Double in
                    let since = Double(hour - (day * 24 + 10))
                    switch since {
                    case -12 ... 0: return -(since + 12) * 0.6
                    case 0 ... 12: return -7.2 - since * 0.4
                    case 12 ... 24: return -12 + (since - 12)
                    default: return 0
                    }
                }.reduce(0, +)
                return 1_015 + waves + front
            }
            let history = (0 ... 30 * 24 + 10).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let forecast = (30 * 24 + 11 ... 30 * 24 + 34).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast
                )
            }
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { WeatherForecast(readings: forecast) }.eraseToAnyUnitOfWork()
            }
            Container.weatherForecastService.register { forecastService }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(true)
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
            try await Container.pressureHistoryStore().append(history).execute()
            let starts = [10, 20].map { day in dayZero.addingTimeInterval(Double(day * 24 + 10) * 3_600) }
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: nil,
                    trainedThrough: .distantPast,
                    migrainesLogged: 2,
                    alert: HighRiskAlert()
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let matchNotification = LocalNotification.forecastMatch(of: PainKind.migraine.category)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            let actualKept = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            guard case .risk(let actual)? = assessment?.assessment(of: PainKind.migraine.category) else {
                Issue.record("No risk was worked out")
                return
            }

            #expect(!actual.match.matches.isEmpty)
            #expect(actualKept?.alert.lastMatched == nil)
            #expect(actualKept?.alert.lastMatchSent == nil)
            verify(notifications).post(.value(matchNotification)).called(.never)
        }
    }

    // The person had it on two days ago, when the weather matched and they were told, then turned it
    // off. A risk worked out while it is off records no match; turned on again while the same match
    // shows, the next risk tells them of it.
    @Test func turningTheMatchNotificationOffAndOnTellsOfAMatchAlreadyShowing() async throws {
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
            let dayZero = Date(timeIntervalSince1970: 1_797_379_200 - 30 * 24 * 3_600)
            let now = dayZero.addingTimeInterval(Double(30 * 24 + 10) * 3_600 + 20 * 60)
            func pressure(at hour: Int) -> Double {
                let waves = 0.8 * sin(Double(hour) * 0.9) + 0.5 * cos(Double(hour) * 0.37)
                let front = [10, 20, 30].map { (day: Int) -> Double in
                    let since = Double(hour - (day * 24 + 10))
                    switch since {
                    case -12 ... 0: return -(since + 12) * 0.6
                    case 0 ... 12: return -7.2 - since * 0.4
                    case 12 ... 24: return -12 + (since - 12)
                    default: return 0
                    }
                }.reduce(0, +)
                return 1_015 + waves + front
            }
            let history = (0 ... 30 * 24 + 10).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let forecast = (30 * 24 + 11 ... 30 * 24 + 34).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast
                )
            }
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { WeatherForecast(readings: forecast) }.eraseToAnyUnitOfWork()
            }
            Container.weatherForecastService.register { forecastService }
            // The switch the person flips, read at each risk.
            final class Switch: Sendable {
                let isOn = Mutex(false)
            }
            let matchSwitch = Switch()
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willProduce { matchSwitch.isOn.withLock { $0 } }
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
            try await Container.pressureHistoryStore().append(history).execute()
            let starts = [10, 20].map { day in dayZero.addingTimeInterval(Double(day * 24 + 10) * 3_600) }
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: nil,
                    trainedThrough: .distantPast,
                    migrainesLogged: 2,
                    alert: HighRiskAlert(lastMatched: true, lastMatchSent: now.addingTimeInterval(-2 * 24 * 3_600))
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let matchNotification = LocalNotification.forecastMatch(of: PainKind.migraine.category)

            let expectedSent = now

            let sut = Container.migraineRiskService()
            let whileOff = try await sut.assessment().execute()
            let keptWhileOff = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            matchSwitch.isOn.withLock { $0 = true }
            _ = try await sut.assessment().execute()
            let actualKept = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            guard case .risk(let actual) = whileOff.assessment(of: PainKind.migraine.category) else {
                Issue.record("No risk was worked out")
                return
            }

            #expect(!actual.match.matches.isEmpty)
            #expect(keptWhileOff?.alert.lastMatched == false)
            #expect(actualKept?.alert.lastMatched == true)
            #expect(actualKept?.alert.lastMatchSent == expectedSent)
            verify(notifications).post(.value(matchNotification)).called(.once)
        }
    }

    // One went out two hours ago, then the weather stopped matching; matching again the same day sends
    // none, and the record keeps the time of the one that went out.
    @Test func aSecondMatchTheSameDaySendsNone() async throws {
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
            let dayZero = Date(timeIntervalSince1970: 1_797_379_200 - 30 * 24 * 3_600)
            let now = dayZero.addingTimeInterval(Double(30 * 24 + 10) * 3_600 + 20 * 60)
            func pressure(at hour: Int) -> Double {
                let waves = 0.8 * sin(Double(hour) * 0.9) + 0.5 * cos(Double(hour) * 0.37)
                let front = [10, 20, 30].map { (day: Int) -> Double in
                    let since = Double(hour - (day * 24 + 10))
                    switch since {
                    case -12 ... 0: return -(since + 12) * 0.6
                    case 0 ... 12: return -7.2 - since * 0.4
                    case 12 ... 24: return -12 + (since - 12)
                    default: return 0
                    }
                }.reduce(0, +)
                return 1_015 + waves + front
            }
            let history = (0 ... 30 * 24 + 10).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let forecast = (30 * 24 + 11 ... 30 * 24 + 34).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast
                )
            }
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { WeatherForecast(readings: forecast) }.eraseToAnyUnitOfWork()
            }
            Container.weatherForecastService.register { forecastService }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(true)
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
            try await Container.pressureHistoryStore().append(history).execute()
            let starts = [10, 20].map { day in dayZero.addingTimeInterval(Double(day * 24 + 10) * 3_600) }
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: nil,
                    trainedThrough: .distantPast,
                    migrainesLogged: 2,
                    alert: HighRiskAlert(lastMatched: false, lastMatchSent: now.addingTimeInterval(-2 * 3_600))
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let matchNotification = LocalNotification.forecastMatch(of: PainKind.migraine.category)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            let actualKept = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            guard case .risk(let actual)? = assessment?.assessment(of: PainKind.migraine.category) else {
                Issue.record("No risk was worked out")
                return
            }

            let expectedSent = now.addingTimeInterval(-2 * 3_600)

            #expect(!actual.match.matches.isEmpty)
            #expect(actualKept?.alert.lastMatched == true)
            #expect(actualKept?.alert.lastMatchSent == expectedSent)
            verify(notifications).post(.value(matchNotification)).called(.never)
        }
    }

    // On, but the person refused notifications: the match still shows, and nothing counts as sent.
    @Test func aPersonWhoRefusedNotificationsGetsTheMatchAndNoNotification() async throws {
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
            let dayZero = Date(timeIntervalSince1970: 1_797_379_200 - 30 * 24 * 3_600)
            let now = dayZero.addingTimeInterval(Double(30 * 24 + 10) * 3_600 + 20 * 60)
            func pressure(at hour: Int) -> Double {
                let waves = 0.8 * sin(Double(hour) * 0.9) + 0.5 * cos(Double(hour) * 0.37)
                let front = [10, 20, 30].map { (day: Int) -> Double in
                    let since = Double(hour - (day * 24 + 10))
                    switch since {
                    case -12 ... 0: return -(since + 12) * 0.6
                    case 0 ... 12: return -7.2 - since * 0.4
                    case 12 ... 24: return -12 + (since - 12)
                    default: return 0
                    }
                }.reduce(0, +)
                return 1_015 + waves + front
            }
            let history = (0 ... 30 * 24 + 10).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let forecast = (30 * 24 + 11 ... 30 * 24 + 34).map { hour in
                PressureReading(
                    pressure: Measurement(value: pressure(at: hour), unit: .hectopascals),
                    timestamp: dayZero.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast
                )
            }
            let lastPlace = MockLocationService()
            given(lastPlace).lastKnownLocation().willProduce {
                DeferredTask { Optional(LocationService::Coordinate(latitude: 51.51, longitude: -0.13)) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { lastPlace }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { WeatherForecast(readings: forecast) }.eraseToAnyUnitOfWork()
            }
            Container.weatherForecastService.register { forecastService }
            let matchPreference = MockMatchNotificationPreference()
            given(matchPreference).isOn.willReturn(true)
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
            try await Container.pressureHistoryStore().append(history).execute()
            let starts = [10, 20].map { day in dayZero.addingTimeInterval(Double(day * 24 + 10) * 3_600) }
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: nil,
                    trainedThrough: .distantPast,
                    migrainesLogged: 2,
                    alert: HighRiskAlert()
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let matchNotification = LocalNotification.forecastMatch(of: PainKind.migraine.category)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessment = await risks.next()
            let actualKept = try await Container.migraineModelStore().models().execute()[PainKind.migraine.category]
            guard case .risk(let actual)? = assessment?.assessment(of: PainKind.migraine.category) else {
                Issue.record("No risk was worked out")
                return
            }

            #expect(!actual.match.matches.isEmpty)
            #expect(actualKept?.alert.lastMatched == true)
            #expect(actualKept?.alert.lastMatchSent == nil)
            verify(notifications).post(.value(matchNotification)).called(.never)
        }
    }
}
