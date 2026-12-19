import Afluent
import BarometerService
import CalendarService
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigrainePrediction
import Mockable
import PressureHistory
import Synchronization
import Testing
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
            let calendarService = MockCalendarService()
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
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
            var weights = [Double](repeating: 0, count: 24)
            weights[5] = -1
            let model = try JSONDecoder().decode(LogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "featureSet": "pressure",
                "means": [Double](repeating: 0, count: 12),
                "deviations": [Double](repeating: 1, count: 12),
                "varies": [Bool](repeating: true, count: 24),
                "weights": weights,
                "bias": -2.0
            ] as [String: Any]))
            for day in 16 ... 20 {
                let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                let jointPain = MigraineEntry(start: start.addingTimeInterval(3_600), kind: .jointPain(.knees))
                try await Container.migraineLogStore().append(jointPain).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: .logisticRegression(model),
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
            Container.migraineRiskNotifications.register { notifications }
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
            let calendarService = MockCalendarService()
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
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
            var weights = [Double](repeating: 0, count: 24)
            weights[5] = -1
            let model = try JSONDecoder().decode(LogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "featureSet": "pressure",
                "means": [Double](repeating: 0, count: 12),
                "deviations": [Double](repeating: 1, count: 12),
                "varies": [Bool](repeating: true, count: 24),
                "weights": weights,
                "bias": -2.0
            ] as [String: Any]))
            let kinds: [PainKind] = [.migraine, .headache, .jointPain(.hands), .backPain]
            for (offset, kind) in kinds.enumerated() {
                for day in 16 ... 20 {
                    let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600 + Double(offset) * 3_600)
                    try await Container.migraineLogStore().append(MigraineEntry(start: start, kind: kind)).execute()
                }
            }
            let kept = StoredMigraineModel(
                predictor: .logisticRegression(model),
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
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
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
            let calendarService = MockCalendarService()
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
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
            given(history).entries(in: .any).willProduce { _ in DeferredTask { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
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
    // joint pain are logged, whose fit can't read the history: joint pain's record is unknown, so no
    // model is kept, though migraine's record is remembered.
    @Test func aKindWhoseFitFailsWithItsRecordUnknownKeepsNoModelOfAnyKind() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            let calendarService = MockCalendarService()
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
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
            var weights = [Double](repeating: 0, count: 24)
            weights[5] = -1
            let model = try JSONDecoder().decode(LogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "featureSet": "pressure",
                "means": [Double](repeating: 0, count: 12),
                "deviations": [Double](repeating: 1, count: 12),
                "varies": [Bool](repeating: true, count: 24),
                "weights": weights,
                "bias": -2.0
            ] as [String: Any]))
            var migraines: [MigraineEntry] = []
            for day in 16 ... 20 {
                let migraine = MigraineEntry(start: midnight.addingTimeInterval(Double(-day) * 24 * 3_600))
                try await Container.migraineLogStore().append(migraine).execute()
                migraines.append(migraine)
            }
            let kept = StoredMigraineModel(
                predictor: .logisticRegression(model),
                trainedThrough: midnight,
                migrainesLogged: 5,
                alert: HighRiskAlert()
            )
            let storeReads = Mutex(0)
            let store = MockMigraineModelStore()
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
            given(history).entries(in: .any).willProduce { _ in
                let read = historyReads.withLock { reads in
                    reads += 1
                    return reads
                }
                return DeferredTask {
                    guard read == 1 else { throw PressureHistoryError.cannotFetch }
                    return readings
                }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected = RiskAssessments<PainKind.Category>.assessed([
                PainKind.migraine.category: .insufficientData(.migraines(remaining: 1)),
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
            let calendarService = MockCalendarService()
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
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
            var weights = [Double](repeating: 0, count: 24)
            weights[5] = -1
            let model = try JSONDecoder().decode(LogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "featureSet": "pressure",
                "means": [Double](repeating: 0, count: 12),
                "deviations": [Double](repeating: 1, count: 12),
                "varies": [Bool](repeating: true, count: 24),
                "weights": weights,
                "bias": -2.0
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
                predictor: .logisticRegression(model),
                trainedThrough: midnight,
                migrainesLogged: 5,
                alert: HighRiskAlert()
            )
            let storeReads = Mutex(0)
            let store = MockMigraineModelStore()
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
            given(history).entries(in: .any).willProduce { _ in
                let read = historyReads.withLock { reads in
                    reads += 1
                    return reads
                }
                return DeferredTask {
                    guard read == 1 else { throw PressureHistoryError.cannotFetch }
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
            Container.migraineRiskNotifications.register { notifications }
            let expectedAssessment = RiskAssessment.unavailable
            let expectedRecord: HighRiskAlert? = HighRiskAlert(lastLevel: .high, lastSent: now)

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

    // Migraine's first risk, moderate, is worked out at 06:20, before the pressure falls, with the
    // store read.
    // At 09:20 the pressure has fallen and migraine's risk turns high, but the store can't be read for
    // now and the service remembers no record of joint pain, logged once: no kind is notified, as
    // migraine's notification couldn't be kept and could go out again after a relaunch.
    @Test func aKindWhoseRecordIsUnknownHoldsBackEveryKindsNotification() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            let calendarService = MockCalendarService()
            given(calendarService).load(in: .any, calendar: .any).willProduce { _, _ in DeferredTask { CalendarLoad?.none }.eraseToAnyUnitOfWork() }
            Container.calendarService.register { calendarService }
            let healthService = MockHealthService()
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
            // Twelve days of hourly weather, steady at 1015 hPa but for a fall of 6 hPa over the three
            // hours to 09:00 every other day, each followed by a migraine at 10:00: the model fitted
            // to them calls 09:00 on day 11 high.
            let readings = (0 ..< 12 * 24).map { hour in
                let fallDay = (hour / 24) % 2 == 1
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
            let jointPain = MigraineEntry(start: midnight.addingTimeInterval(4 * 24 * 3_600), kind: .jointPain(.knees))
            try await Container.migraineLogStore().append(jointPain).execute()
            let storeReads = Mutex(0)
            let store = MockMigraineModelStore()
            given(store).models().willProduce {
                let read = storeReads.withLock { reads in
                    reads += 1
                    return reads
                }
                return DeferredTask {
                    guard read == 1 else { throw MigraineModelStoreError.cannotRead }
                    return [:]
                }.eraseToAnyUnitOfWork()
            }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let now = Mutex(midnight.addingTimeInterval((11 * 24 + 6) * 3_600 + 20 * 60))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected: [RiskLevel?] = [.moderate, .high]

            let sut = Container.migraineRiskService()
            let first = try await sut.assessment().execute().assessment(of: PainKind.migraine.category).level
            now.withLock { $0 = midnight.addingTimeInterval((11 * 24 + 9) * 3_600 + 20 * 60) }
            let second = try await sut.assessment().execute().assessment(of: PainKind.migraine.category).level
            let actual = [first, second]

            #expect(actual == expected)
            verify(notifications).post(.any).called(.never)
            verify(store).keep(.any).called(.once)
        }
    }
}
