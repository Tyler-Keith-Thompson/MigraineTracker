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
import WatchMovement
import WeatherHistory
@testable import MigraineRiskService

// What the service keeps and reads for each kind of pain: each kind's own model, the history read
// once for every kind, and the models left as they were when a kind's risk can't be worked out. Times
// count from 2026-12-16 00:00 UTC; the risk is worked out at 2026-12-17 00:20, so a model kept fits
// the hours through 2026-12-16 00:00.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceKindStoreTests {
    // Migraine's model is kept for this hour and five migraines, and five episodes of joint pain are
    // logged too: joint pain's model is fitted for joint pain, and the history holds no hours before
    // them, so it has no risk, whatever migraine's says.
    @Test func aKindIsNeverAssessedWithAnotherKindsModel() async throws {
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
            for day in 16 ... 20 {
                let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                let jointPain = MigraineEntry(start: start.addingTimeInterval(3_600), kind: .jointPain(.knees))
                try await Container.migraineLogStore().append(jointPain).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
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
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expectedMigraine: RiskLevel? = .high
            let expectedJointPain = RiskAssessment.insufficientData(.migraineHours)

            let sut = Container.migraineRiskService()
            let actual = try await sut.assessment().execute()

            #expect(actual.assessment(of: PainKind.migraine.category).level == expectedMigraine)
            #expect(actual.assessment(of: PainKind.jointPain(nil).category) == expectedJointPain)
        }
    }

    // Migraine's and headache's models are kept for this hour, so each reads the recent features;
    // joint pain and back pain have none, so each is fitted from the year before. The history is read
    // once for both fits and once for both features.
    @Test func theHistoryIsReadOnceForEveryKindsFitAndOnceForEveryKindsFeatures() async throws {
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
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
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
            let kinds: [PainKind] = [.migraine, .headache, .jointPain(.hands), .backPain]
            for (offset, kind) in kinds.enumerated() {
                for day in 16 ... 20 {
                    let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600 + Double(offset) * 3_600)
                    try await Container.migraineLogStore().append(MigraineEntry(start: start, kind: kind)).execute()
                }
            }
            let kept = StoredMigraineModel(
                predictor: .bayesianLogisticRegression(model),
                trainedThrough: midnight,
                migrainesLogged: 5,
                alert: HighRiskAlert()
            )
            try await Container.migraineModelStore().keep([PainKind.migraine.category: kept, PainKind.headache.category: kept]).execute()
            let readings: [PressureHistoryEntry] = [
                .reading(PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather)),
                .reading(PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                ))
            ]
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expected: [PainKind.Category: RiskLevel?] = [
                PainKind.migraine.category: .high,
                PainKind.headache.category: .high,
                PainKind.jointPain(nil).category: nil,
                PainKind.backPain.category: nil
            ]

            let sut = Container.migraineRiskService()
            let actual = try await sut.assessment().execute().byKind.mapValues(\.level)

            #expect(actual == expected)
            verify(history).entries(in: .any).called(2)
        }
    }

    // Migraine's model was kept for an hour before, so it is fitted again, and the history can't be
    // read: the model kept, and its alert record, stay as they were.
    @Test func aKindWhoseHistoryCannotBeReadKeepsTheModelItHad() async throws {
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
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
            for day in 16 ... 20 {
                let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            let kept = StoredMigraineModel(
                predictor: .insufficientData(.migraineHours),
                trainedThrough: midnight.addingTimeInterval(-3_600),
                migrainesLogged: 5,
                alert: HighRiskAlert(lastLevel: .high, lastSent: now.addingTimeInterval(-2 * 3_600))
            )
            try await Container.migraineModelStore().keep([PainKind.migraine.category: kept]).execute()
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            Container.localNotifications.register { MockLocalNotifications() }
            let expectedAssessment = RiskAssessment.unavailable
            let expectedModels = [PainKind.migraine.category: kept]

            let sut = Container.migraineRiskService()
            let actualAssessment = try await sut.assessment().execute().assessment(of: PainKind.migraine.category)
            let actualModels = try await Container.migraineModelStore().models().execute()

            #expect(actualAssessment == expectedAssessment)
            #expect(actualModels == expectedModels)
        }
    }

    // The first risk is worked out with migraine's model kept, so the service remembers migraine's
    // alert record. Then the store can't be read for now, a migraine is removed and five episodes of
    // joint pain are logged, and neither kind's fit can read the history: joint pain's record is
    // unknown, so no model is kept, though migraine's record is remembered.
    @Test func aKindWhoseFitFailsWithItsRecordUnknownKeepsNoModelOfAnyKind() async throws {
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
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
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
            var migraines: [MigraineEntry] = []
            for day in 16 ... 20 {
                let migraine = MigraineEntry(start: midnight.addingTimeInterval(Double(-day) * 24 * 3_600))
                try await Container.migraineLogStore().append(migraine).execute()
                migraines.append(migraine)
            }
            let kept = StoredMigraineModel(
                predictor: .bayesianLogisticRegression(model),
                trainedThrough: midnight,
                migrainesLogged: 5,
                alert: HighRiskAlert()
            )
            let storeReads = Mutex(0)
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce {
                let read = storeReads.withLock { reads in
                    reads += 1
                    return reads
                }
                return DeferredTask {
                    guard read == 1 else { throw MigraineModelStoreError.cannotRead }
                    return [PainKind.migraine.category: kept]
                }.eraseToAnyUnitOfWork()
            }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let readings: [PressureHistoryEntry] = [
                .reading(PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather)),
                .reading(PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                ))
            ]
            let historyReads = Mutex(0)
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in
                let read = historyReads.withLock { reads in
                    reads += 1
                    return reads
                }
                return DeferredTask {
                    // The first risk reads the recent hours, then the year its match is read from.
                    guard read <= 2 else { throw PressureHistoryError.cannotFetch }
                    return readings
                }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expected = RiskAssessments<PainKind.Category>.assessed([
                PainKind.migraine.category: .unavailable,
                PainKind.jointPain(nil).category: .unavailable
            ])

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            try await Container.migraineLogStore().remove(migraines[0]).execute()
            for day in 16 ... 20 {
                let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600 + 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start, kind: .jointPain(.knees))).execute()
            }
            let actual = try await sut.assessment().execute()

            #expect(actual == expected)
            verify(store).keep(.any).called(.once)
        }
    }

    // The first risk is worked out with migraine's and headache's models kept for this hour, both
    // high, and each is notified. Then the store can't be read for now, a headache is removed, so
    // headache has too few entries for a model, and migraine's fit can't read the history: the models
    // are kept, as every kind's record is remembered, and migraine's record is kept with them.
    @Test func aKindWhoseFitFailsWithItsRecordRememberedKeepsItsRecord() async throws {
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
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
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
            var headaches: [MigraineEntry] = []
            for day in 16 ... 20 {
                let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                let headache = MigraineEntry(start: start.addingTimeInterval(3_600), kind: .headache)
                try await Container.migraineLogStore().append(headache).execute()
                headaches.append(headache)
            }
            let kept = StoredMigraineModel(
                predictor: .bayesianLogisticRegression(model),
                trainedThrough: midnight,
                migrainesLogged: 5,
                alert: HighRiskAlert()
            )
            let storeReads = Mutex(0)
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce {
                let read = storeReads.withLock { reads in
                    reads += 1
                    return reads
                }
                return DeferredTask {
                    guard read == 1 else { throw MigraineModelStoreError.cannotRead }
                    return [PainKind.migraine.category: kept, PainKind.headache.category: kept]
                }.eraseToAnyUnitOfWork()
            }
            let keptModels = Mutex<[[PainKind.Category: StoredMigraineModel]]>([])
            given(store).keep(.any).willProduce { models in
                keptModels.withLock { $0.append(models) }
                return DeferredTask {}.eraseToAnyUnitOfWork()
            }
            Container.migraineModelStore.register { store }
            let readings: [PressureHistoryEntry] = [
                .reading(PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather)),
                .reading(PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                ))
            ]
            let historyReads = Mutex(0)
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in
                let read = historyReads.withLock { reads in
                    reads += 1
                    return reads
                }
                return DeferredTask {
                    // The first risk reads the recent hours, then the year its match is read from.
                    guard read <= 2 else { throw PressureHistoryError.cannotFetch }
                    return readings
                }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expectedAssessment = RiskAssessment.unavailable
            let expectedRecord: HighRiskAlert? = HighRiskAlert(lastLevel: .high, lastSent: now, lastMatched: false)

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            try await Container.migraineLogStore().remove(headaches[0]).execute()
            let actualAssessment = try await sut.assessment().execute().assessment(of: PainKind.migraine.category)
            let actualRecord = keptModels.withLock { $0.last?[PainKind.migraine.category]?.alert }

            #expect(actualAssessment == expectedAssessment)
            #expect(actualRecord == expectedRecord)
            verify(store).keep(.any).called(2)
        }
    }

    // Migraine's first risk, low, is worked out at 06:20 on day 23, inside the quiet hours (22:00 to
    // 08:00), before the pressure falls, with the store read: migraine's record holds the night's peak,
    // at 02:00, to ask about once they end. Joint pain is logged after it. At 09:20 the quiet hours
    // have ended, the pressure has fallen and migraine's risk turns high, but the store can't be read
    // for now and the service remembers no record of joint pain: no kind is notified, not even the
    // night's question, as migraine's notification couldn't be kept and could go out again after a
    // relaunch. (The high risk itself is too early to tell, which asks nothing; the night's question
    // is what migraine's remembered record would send.)
    @Test func aKindWhoseRecordIsUnknownHoldsBackEveryKindsNotification() async throws {
        try await withTestContainer {
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let quietHours = try QuietHours(start: 22 * 60, end: 8 * 60)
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
                let preference = MockQuietHoursPreference()
                given(preference).quietHours.willReturn(quietHours)
                return preference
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
            // Twenty-four days of hourly weather, steady at 1015 hPa but for a fall of 6 hPa over the
            // three hours to 09:00 on days 1, 3, 5, 7, 9 and 23, the first five each followed by a
            // migraine at 10:00: the model fitted to them calls 09:00 on day 23 high.
            let readings = (0 ..< 24 * 24).map { hour in
                let fallDay = [1, 3, 5, 7, 9, 23].contains(hour / 24)
                let pressure = fallDay && (7 ... 9).contains(hour % 24) ? 1_015 - 2 * Double(hour % 24 - 6) : 1_015
                return PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            try await Container.pressureHistoryStore().append(readings).execute()
            for day in [1, 3, 5, 7, 9] {
                let start = midnight.addingTimeInterval(Double(day * 24 + 10) * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            let nightsPeak = HighRiskAlert(
                lastLevel: .low,
                quietPeak: QuietPeak(
                    hour: midnight.addingTimeInterval((23 * 24 + 2) * 3_600),
                    probability: 0.5,
                    quietSince: midnight.addingTimeInterval((22 * 24 + 22) * 3_600)
                )
            )
            let storeReads = Mutex(0)
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce {
                let read = storeReads.withLock { reads in
                    reads += 1
                    return reads
                }
                return DeferredTask {
                    guard read == 1 else { throw MigraineModelStoreError.cannotRead }
                    return [PainKind.migraine.category: StoredMigraineModel(
                        predictor: nil,
                        trainedThrough: .distantPast,
                        migrainesLogged: 5,
                        alert: nightsPeak
                    )]
                }.eraseToAnyUnitOfWork()
            }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let now = Mutex(midnight.addingTimeInterval((23 * 24 + 6) * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expected: [RiskLevel?] = [.low, .high]

            let sut = Container.migraineRiskService()
            let first = try await sut.assessment().execute().assessment(of: PainKind.migraine.category).level
            let jointPain = MigraineEntry(start: midnight.addingTimeInterval(4 * 24 * 3_600), kind: .jointPain(.knees))
            try await Container.migraineLogStore().append(jointPain).execute()
            now.withLock { $0 = midnight.addingTimeInterval((23 * 24 + 9) * 3_600 + 20 * 60) }
            let second = try await sut.assessment().execute().assessment(of: PainKind.migraine.category).level
            let actual = [first, second]

            #expect(actual == expected)
            verify(notifications).post(.any).called(.never)
            verify(store).keep(.any).called(.once)
        }
    }
}
