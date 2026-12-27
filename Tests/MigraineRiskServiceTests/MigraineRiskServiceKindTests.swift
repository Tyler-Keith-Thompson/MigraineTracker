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
import RiskQuestionModule
import Testing
import TrainingSetModule
import WatchMovement
import WeatherHistory
@testable import MigraineRiskService

// The risk service against the real history, migraine log and model store, kept in memory, with the
// wall clock and the notifications mocked: one model for each kind of pain, each learning from that
// kind's entries alone. Times count from 2026-12-16 00:00 UTC.
// Fitting a model to thirty migraines takes seconds in a debug build, so the limit, there only to
// end a hang, leaves room for a slower or busier machine.
@Suite(.timeLimit(.minutes(3)))
struct MigraineRiskServiceKindTests {
    // Four migraines and one entry of each other kind, and one reading, too few hours for any: each
    // kind is assessed on its own, and each model kept says how many of its kind were logged.
    @Test func eachKindIsAssessedFromItsOwnEntriesAlone() async throws {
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
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            // GMT, in a region whose holidays the app doesn't know, as a training set counts by default.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather)
            ]).execute()
            let jaw = PainKind.other(name: try PainName("Jaw"))
            let others: [PainKind] = [.headache, .jointPain(.knees), .backPain, jaw]
            for day in 0 ..< 4 {
                let start = midnight.addingTimeInterval(Double(day - 10) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: start.addingTimeInterval(3_600), kind: others[day])).execute()
            }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.localNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessments<PainKind.Category>.assessed([
                PainKind.migraine.category: .insufficientData(.migraineHours),
                PainKind.headache.category: .insufficientData(.migraineHours),
                PainKind.jointPain(nil).category: .insufficientData(.migraineHours),
                PainKind.backPain.category: .insufficientData(.migraineHours),
                jaw.category: .insufficientData(.migraineHours)
            ])
            let expectedLogged: [PainKind.Category: Int] = [
                PainKind.migraine.category: 4,
                PainKind.headache.category: 1,
                PainKind.jointPain(nil).category: 1,
                PainKind.backPain.category: 1,
                jaw.category: 1
            ]

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()
            let actualLogged = try await Container.migraineModelStore().models().execute().mapValues(\.migrainesLogged)

            #expect(actual == expected)
            #expect(actualLogged == expectedLogged)
        }
    }

    // Joint pain in the hands, the knees and nowhere said is one kind: five entries of it, which is
    // enough for a model, and the history's one reading too few hours before them to fit one.
    @Test func jointPainAnywhereIsOneKind() async throws {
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
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            // GMT, in a region whose holidays the app doesn't know, as a training set counts by default.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather)
            ]).execute()
            let kinds: [PainKind] = [.jointPain(.hands), .jointPain(.knees), .jointPain(nil), .jointPain(.knees), .jointPain(.other)]
            for (day, kind) in kinds.enumerated() {
                let start = midnight.addingTimeInterval(Double(day - 10) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start, kind: kind)).execute()
            }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.localNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessments<PainKind.Category>.assessed([PainKind.jointPain(.hips).category: .insufficientData(.migraineHours)])

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
        }
    }

    // Names the person typed differently, by case and by spaces, are one kind: three entries of it.
    @Test func namesThatDifferOnlyInCaseAndWhitespaceAreOneKind() async throws {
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
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            // GMT, in a region whose holidays the app doesn't know, as a training set counts by default.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let names = ["Sinus pain", "sinus  PAIN", "SinusPain"]
            for (day, name) in names.enumerated() {
                let start = midnight.addingTimeInterval(Double(day - 10) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start, kind: .other(name: try PainName(name)))).execute()
            }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.localNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessments<PainKind.Category>.assessed([
                PainKind.other(name: try PainName("sinus pain")).category: .insufficientData(.migraineHours)
            ])
            // The newest entry's spelling names the kind.
            let expectedName = "SinusPain"

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()
            let actualName = actual?.byKind.keys.first?.kind.name

            #expect(actual == expected)
            #expect(actualName == expectedName)
        }
    }

    // Twenty-four days of hourly weather, steady at 1015 hPa but for a fall of 6 hPa over the three
    // hours to 09:00 on days 1, 3, 5, 7, 9 and 23, the first five each followed by a headache at
    // 10:00, and four migraines on the days between: each kind's model is fitted to its own entries
    // alone, the migraine's to hours its migraines followed no fall, both counting from the first
    // headache, when the person began logging.
    @Test func eachKindsRiskIsItsOwnModelsFittedToItsOwnEntries() async throws {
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
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            // GMT, in a region whose holidays the app doesn't know, as a training set counts by default.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let readings = (0 ..< 24 * 24).map { hour in
                let fallDay = [1, 3, 5, 7, 9, 23].contains(hour / 24)
                let pressure = fallDay && (7 ... 9).contains(hour % 24) ? 1_015 - 2 * Double(hour % 24 - 6) : 1_015
                return PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let headaches = [1, 3, 5, 7, 9].map { midnight.addingTimeInterval(Double($0 * 24 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            let migraines = [2, 4, 6, 8].map { midnight.addingTimeInterval(Double($0 * 24 + 10) * 3_600) }
            // Each entry known from its start, as the log would say of one logged at once.
            let logged = headaches.map { MigraineEntry(start: $0, kind: .headache) } + migraines.map { MigraineEntry(start: $0) }
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { logged }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            func painLog(ofItsOwn kind: PainLog.Kind) -> PainLog {
                PainLog(
                    entries: headaches.map { PainLog.Entry(start: $0, kind: .headache, isOwnKind: kind == .headache) }
                        + migraines.map { PainLog.Entry(start: $0, kind: .migraine, isOwnKind: kind == .migraine) },
                    ownKind: kind,
                    loggingStart: headaches[0]
                )
            }
            let now = midnight.addingTimeInterval((23 * 24 + 9) * 3_600 + 20 * 60)
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let trainedThrough = midnight.addingTimeInterval((22 * 24 + 9) * 3_600)
            let entries = readings.map(PressureHistoryEntry.reading)
            let trainingSet = try TrainingSet(
                entries: entries,
                migraineStarts: headaches,
                hours: trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough,
                log: painLog(ofItsOwn: .headache)
            )
            let migraineSet = try TrainingSet(
                entries: entries,
                migraineStarts: migraines,
                hours: trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough,
                log: painLog(ofItsOwn: .migraine)
            )
            // The history up to now, as the service reads it, so nothing follows the hour.
            let features = try #require(try TrainingSet(
                entries: entries.filter { $0.timestamp <= now },
                migraineStarts: [],
                hours: now.addingTimeInterval(-3 * 3_600) ..< now
            ).examples.last?.features)
            guard case .bayesianLogisticRegression(let headacheModel) = MigrainePredictor(
                examples: trainingSet.examples,
                migrainesLogged: 5,
                loggingStart: headaches[0]
            ) else {
                Issue.record("Five headaches and 24 days of weather fit no model")
                return
            }
            guard case .bayesianLogisticRegression(let migraineModel) = MigrainePredictor(
                examples: migraineSet.examples,
                migrainesLogged: 4,
                loggingStart: headaches[0]
            ) else {
                Issue.record("Four migraines and 24 days of weather fit no model")
                return
            }
            let headacheFeatures = features.reading(painLog(ofItsOwn: .headache), now: now)
            let migraineFeatures = features.reading(painLog(ofItsOwn: .migraine), now: now)
            let expected = RiskAssessments<PainKind.Category>.assessed([
                PainKind.headache.category: .risk(headacheModel.risk(of: headacheFeatures, migrainesLogged: 5)),
                PainKind.migraine.category: .risk(migraineModel.risk(of: migraineFeatures, migrainesLogged: 4))
            ])

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
            #expect(actual?.assessment(of: PainKind.headache.category).level == .high)
            #expect(actual?.assessment(of: PainKind.migraine.category).level != .high)
        }
    }

    // Thirty headaches and one migraine over 75 days of weather with humidity: the migraine's model
    // reads the humidity, the time and the log, the headaches in it, from its one, as the headache's
    // does from its thirty.
    @Test func eachKindsModelReadsEveryFeatureFromItsFirstEntry() async throws {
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
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            // GMT, in a region whose holidays the app doesn't know, as a training set counts by default.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            func reading(at hour: Int) -> PressureReading {
                let hectopascals = 1_010 + Double(hour % 7)
                let humidity = 50 + Double(hour % 11) * 2
                return PressureReading(
                    pressure: Measurement(value: hectopascals, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: humidity)
                )
            }
            let readings = (0 ..< 75 * 24).map(reading)
            let headaches = (0 ..< 30).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            let migraines = [midnight.addingTimeInterval(640 * 3_600)]
            try await Container.pressureHistoryStore().append(readings).execute()
            // Each entry known from its start, as the log would say of one logged at once.
            let logged = headaches.map { MigraineEntry(start: $0, kind: .headache) } + migraines.map { MigraineEntry(start: $0) }
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { logged }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            func painLog(ofItsOwn kind: PainLog.Kind) -> PainLog {
                PainLog(
                    entries: headaches.map { PainLog.Entry(start: $0, kind: .headache, isOwnKind: kind == .headache) }
                        + migraines.map { PainLog.Entry(start: $0, kind: .migraine, isOwnKind: kind == .migraine) },
                    ownKind: kind,
                    loggingStart: headaches[0]
                )
            }
            let now = midnight.addingTimeInterval((74 * 24 + 9) * 3_600 + 20 * 60)
            let trainedThrough = midnight.addingTimeInterval((73 * 24 + 9) * 3_600)
            let hours = trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough
            let entries = readings.map(PressureHistoryEntry.reading)
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expectedHeadache = MigrainePredictor(
                examples: try TrainingSet(entries: entries, migraineStarts: headaches, hours: hours, log: painLog(ofItsOwn: .headache)).examples,
                migrainesLogged: 30,
                loggingStart: headaches[0]
            )
            let expectedMigraine = MigrainePredictor(
                examples: try TrainingSet(entries: entries, migraineStarts: migraines, hours: hours, log: painLog(ofItsOwn: .migraine)).examples,
                migrainesLogged: 1,
                loggingStart: headaches[0]
            )

            // The same hours without the conditions and the log give another model.
            let withoutThem = MigrainePredictor(
                examples: try TrainingSet(
                    entries: readings.map { reading in
                        .reading(PressureReading(pressure: reading.pressure, timestamp: reading.timestamp, source: .weather))
                    },
                    migraineStarts: migraines,
                    hours: hours
                ).examples,
                migrainesLogged: 1,
                loggingStart: headaches[0]
            )

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()

            #expect(actual[PainKind.headache.category]?.predictor == expectedHeadache)
            #expect(actual[PainKind.migraine.category]?.predictor == expectedMigraine)
            #expect(expectedMigraine != withoutThem)
        }
    }

    // The migraine's notification went out an hour ago, so its high risk notifies nothing; joint
    // pain's record is its own, so its high risk notifies, naming joint pain.
    @Test func oneKindsNotificationDoesNotHoldBackAnothers() async throws {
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
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            // GMT, in a region whose holidays the app doesn't know, as a training set counts by default.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            // A model kept for this hour: a fall in the weather's 24-hour change raises the risk, to
            // high at 6 hPa (held to 5 deviations of 1).
            // The intercept is the last weight. Each weight's precision is 10,000, so the risk is the
            // logistic of the weights' sum, against a usual chance of a tenth.
            var weights = [Double](repeating: 0, count: 45)
            weights[5] = -1
            weights[44] = -2
            let precision = (0 ..< 45).flatMap { row in (0 ... row).map { $0 == row ? 100.0 : 0 } }
            let model = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "means": [Double](repeating: 0, count: 215),
                "deviations": [Double](repeating: 1, count: 215),
                "varies": (0 ..< 430).map { $0 % 215 < 22 },
                "weights": weights,
                "precision": precision,
                "usualProbability": 0.1
            ] as [String: Any]))
            let joints: [JointLocation?] = [.hands, .knees, nil, .hips, .knees]
            for (index, day) in (16 ... 20).enumerated() {
                let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                let jointPain = MigraineEntry(start: start.addingTimeInterval(3_600), kind: .jointPain(joints[index]))
                try await Container.migraineLogStore().append(jointPain).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: .bayesianLogisticRegression(model),
                    trainedThrough: midnight,
                    migrainesLogged: 5,
                    alert: HighRiskAlert(lastLevel: .low, lastSent: now.addingTimeInterval(-3_600))
                ),
                PainKind.jointPain(nil).category: StoredMigraineModel(
                    predictor: .bayesianLogisticRegression(model),
                    trainedThrough: midnight,
                    migrainesLogged: 5,
                    alert: HighRiskAlert()
                )
            ]).execute()
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expectedQuestion = RiskQuestion(kind: PainKind.jointPain(nil).category, moment: .now(askedAt: now))
            let expectedTitle = "Is your joint pain flaring?"
            let expectedLevels: [PainKind.Category: RiskLevel?] = [PainKind.migraine.category: .high, PainKind.jointPain(nil).category: .high]
            let expectedRecords: [PainKind.Category: HighRiskAlert] = [
                PainKind.migraine.category: HighRiskAlert(
                    lastLevel: .high,
                    sentThisSpell: false,
                    lastSent: now.addingTimeInterval(-3_600),
                    lastMatched: false
                ),
                PainKind.jointPain(nil).category: HighRiskAlert(lastLevel: .high, lastSent: now, lastMatched: false)
            ]

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actualLevels = await risks.next()?.byKind.mapValues(\.level)
            let actualRecords = try await Container.migraineModelStore().models().execute().mapValues(\.alert)

            #expect(actualLevels == expectedLevels)
            #expect(actualRecords == expectedRecords)
            verify(notifications).post(.matching { notification in
                notification.title == expectedTitle && (try? RiskQuestion(userInfo: notification.userInfo)) == expectedQuestion
            }).called(.once)
            verify(notifications).post(.any).called(.once)
        }
    }

    // The store can't be read for now and the service remembers no record of joint pain, so no model
    // of any kind is kept: keeping them would replace joint pain's record, which may say it notified.
    @Test func aKindWhoseRecordCannotBeReadKeepsNoModelOfAnyKind() async throws {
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
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            // GMT, in a region whose holidays the app doesn't know, as a training set counts by default.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(-86_400))).execute()
            let jointPain = MigraineEntry(start: midnight.addingTimeInterval(-2 * 86_400), kind: .jointPain(.hips))
            try await Container.migraineLogStore().append(jointPain).execute()
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce { DeferredTask { throw MigraineModelStoreError.cannotRead }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight)
            Container.migraineLogClock.register { clock }
            Container.localNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessments<PainKind.Category>.assessed([
                PainKind.migraine.category: .insufficientData(.migraineHours),
                PainKind.jointPain(nil).category: .insufficientData(.migraineHours)
            ])

            let sut = Container.migraineRiskService()
            let actual = try await sut.assessment().execute()

            #expect(actual == expected)
            verify(store).keep(.any).called(.never)
        }
    }

    // A model kept for a kind no longer logged goes with the next models kept.
    @Test func aKindWithNoEntriesLeftIsKeptNoMore() async throws {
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
            let calendarService = MockCalendarService()
            given(calendarService).access.willReturn(.allowed)
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
            given(healthService).featureAccess().willProduce { DeferredTask { HealthFeatureAccess.requested }.eraseToAnyUnitOfWork() }
            given(healthService).medicationAccess().willProduce { DeferredTask { MedicationAccess.noneShared }.eraseToAnyUnitOfWork() }
            given(healthService).healthSamples(in: .any).willProduce { _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            // GMT, in a region whose holidays the app doesn't know, as a training set counts by default.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            gregorian.locale = Locale(identifier: "en_GB")
            let gmt = gregorian
            Container.migraineRiskCalendar.register { gmt }
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(-86_400))).execute()
            try await Container.migraineModelStore().keep([
                PainKind.backPain.category: StoredMigraineModel(
                    predictor: .insufficientData(.migraines(remaining: 4)),
                    trainedThrough: midnight,
                    migrainesLogged: 1,
                    alert: HighRiskAlert()
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight)
            Container.migraineLogClock.register { clock }
            Container.localNotifications.register { MockLocalNotifications() }
            let expected: Set<PainKind.Category> = [PainKind.migraine.category]

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            let actual = Set(try await Container.migraineModelStore().models().execute().keys)

            #expect(actual == expected)
        }
    }
}
