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
import Testing
import TrainingSetModule
@testable import MigraineRiskService

// The risk service against the real history, migraine log and model store, kept in memory, with the
// wall clock and the notifications mocked: one model for each kind of pain, each learning from that
// kind's entries alone. Times count from 2026-12-16 00:00 UTC.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceKindTests {
    // Four migraines and one entry of each other kind: each kind is assessed by its own count, and
    // each model kept says how many of its kind were logged.
    @Test func eachKindIsAssessedFromItsOwnEntriesAlone() async throws {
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
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessments<PainKind.Category>.assessed([
                PainKind.migraine.category: .insufficientData(.migraines(remaining: 1)),
                PainKind.headache.category: .insufficientData(.migraines(remaining: 4)),
                PainKind.jointPain(nil).category: .insufficientData(.migraines(remaining: 4)),
                PainKind.backPain.category: .insufficientData(.migraines(remaining: 4)),
                jaw.category: .insufficientData(.migraines(remaining: 4))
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
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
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
            let names = ["Sinus pain", "sinus  PAIN", "SinusPain"]
            for (day, name) in names.enumerated() {
                let start = midnight.addingTimeInterval(Double(day - 10) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start, kind: .other(name: try PainName(name)))).execute()
            }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessments<PainKind.Category>.assessed([
                PainKind.other(name: try PainName("sinus pain")).category: .insufficientData(.migraines(remaining: 2))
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

    // Twelve days of hourly weather, steady at 1015 hPa but for a fall of 6 hPa over the three hours
    // to 09:00 every other day, each followed by a headache at 10:00, and four migraines on the days
    // between: exactly five headaches fit the headache's model, and four migraines fit none.
    @Test func aKindWithExactlyFiveEntriesHasARiskWhileAnotherWithFourWaits() async throws {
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
            let readings = (0 ..< 12 * 24).map { hour in
                let fallDay = (hour / 24) % 2 == 1
                let pressure = fallDay && (7 ... 9).contains(hour % 24) ? 1_015 - 2 * Double(hour % 24 - 6) : 1_015
                return PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let headaches = [1, 3, 5, 7, 9].map { midnight.addingTimeInterval(Double($0 * 24 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            for start in headaches {
                try await Container.migraineLogStore().append(MigraineEntry(start: start, kind: .headache)).execute()
            }
            for day in [2, 4, 6, 8] {
                let start = midnight.addingTimeInterval(Double(day * 24 + 10) * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            let now = midnight.addingTimeInterval((11 * 24 + 9) * 3_600 + 20 * 60)
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let trainedThrough = midnight.addingTimeInterval((10 * 24 + 9) * 3_600)
            let entries = readings.map(PressureHistoryEntry.reading)
            let trainingSet = try TrainingSet(
                entries: entries,
                migraineStarts: headaches,
                hours: trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough
            )
            let features = try #require(try TrainingSet(
                entries: entries,
                migraineStarts: [],
                hours: now.addingTimeInterval(-3 * 3_600) ..< now
            ).examples.last?.features)
            guard case .logisticRegression(let headacheModel) = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 5) else {
                Issue.record("Five headaches and twelve days of weather fit no model")
                return
            }
            let expected = RiskAssessments<PainKind.Category>.assessed([
                PainKind.headache.category: .risk(MigraineRisk(probability: headacheModel.probability(of: features), migrainesLogged: 5)),
                PainKind.migraine.category: .insufficientData(.migraines(remaining: 1))
            ])

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
        }
    }

    // Thirty headaches and five migraines over 75 days of weather with humidity: the headache's model
    // weighs the conditions too, from its own thirty, and the migraine's the pressure alone, from its
    // five.
    @Test func eachKindsFeatureSetFollowsItsOwnCount() async throws {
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
            let migraines = (0 ..< 5).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 300 + 40) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            for start in headaches {
                try await Container.migraineLogStore().append(MigraineEntry(start: start, kind: .headache)).execute()
            }
            for start in migraines {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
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
            Container.migraineRiskNotifications.register { notifications }
            let expectedHeadache = MigrainePredictor(
                examples: try TrainingSet(entries: entries, migraineStarts: headaches, hours: hours).examples,
                migrainesLogged: 30
            )
            let expectedMigraine = MigrainePredictor(
                examples: try TrainingSet(entries: entries, migraineStarts: migraines, hours: hours).examples,
                migrainesLogged: 5
            )

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actual = try await Container.migraineModelStore().models().execute()

            #expect(actual[PainKind.headache.category]?.predictor == expectedHeadache)
            #expect(actual[PainKind.migraine.category]?.predictor == expectedMigraine)
        }
    }

    // The migraine's notification went out an hour ago, so its high risk notifies nothing; joint
    // pain's record is its own, so its high risk notifies, naming joint pain.
    @Test func oneKindsNotificationDoesNotHoldBackAnothers() async throws {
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
            // A model kept for this hour: a fall in the weather's 24-hour change raises the risk, to
            // high at 6 hPa (held to 5 deviations of 1).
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
            let joints: [JointLocation?] = [.hands, .knees, nil, .hips, .knees]
            for (index, day) in (16 ... 20).enumerated() {
                let start = midnight.addingTimeInterval(Double(-day) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                let jointPain = MigraineEntry(start: start.addingTimeInterval(3_600), kind: .jointPain(joints[index]))
                try await Container.migraineLogStore().append(jointPain).execute()
            }
            try await Container.migraineModelStore().keep([
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: .logisticRegression(model),
                    trainedThrough: midnight,
                    migrainesLogged: 5,
                    alert: HighRiskAlert(lastLevel: .low, lastSent: now.addingTimeInterval(-3_600))
                ),
                PainKind.jointPain(nil).category: StoredMigraineModel(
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
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected = LocalNotification(
                identifier: "highJointPainRisk",
                title: "High joint pain risk",
                body: "The air pressure is changing in a way linked to episodes of joint pain. The risk is high for the next 24 hours."
            )
            let expectedLevels: [PainKind.Category: RiskLevel?] = [PainKind.migraine.category: .high, PainKind.jointPain(nil).category: .high]
            let expectedRecords: [PainKind.Category: HighRiskAlert] = [
                PainKind.migraine.category: HighRiskAlert(lastLevel: .high, lastSent: now.addingTimeInterval(-3_600)),
                PainKind.jointPain(nil).category: HighRiskAlert(lastLevel: .high, lastSent: now)
            ]

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actualLevels = await risks.next()?.byKind.mapValues(\.level)
            let actualRecords = try await Container.migraineModelStore().models().execute().mapValues(\.alert)

            #expect(actualLevels == expectedLevels)
            #expect(actualRecords == expectedRecords)
            verify(notifications).post(.value(expected)).called(.once)
            verify(notifications).post(.any).called(.once)
        }
    }

    // Each kind's notification names it, the migraine's keeping the identifier it had before.
    @Test(arguments: [
        (PainKind.migraine, "highMigraineRisk", "High migraine risk", "migraines"),
        (PainKind.headache, "highHeadacheRisk", "High headache risk", "headaches"),
        (PainKind.jointPain(.knees), "highJointPainRisk", "High joint pain risk", "episodes of joint pain"),
        (PainKind.backPain, "highBackPainRisk", "High back pain risk", "episodes of back pain")
    ])
    func eachKindsNotificationNamesIt(kind: PainKind, identifier: String, title: String, plural: String) {
        let expected = LocalNotification(
            identifier: identifier,
            title: title,
            body: "The air pressure is changing in a way linked to \(plural). The risk is high for the next 24 hours."
        )

        let actual = LocalNotification.highRisk(of: kind.category)

        #expect(actual == expected)
    }

    @Test func anotherKindsNotificationNamesItAsThePersonWroteIt() throws {
        let kind = PainKind.other(name: try PainName("Sinus  Pain"))
        let expected = LocalNotification(
            identifier: "highRisk:sinuspain",
            title: "High Sinus  Pain risk",
            body: "The air pressure is changing in a way linked to episodes of Sinus  Pain. The risk is high for the next 24 hours."
        )

        let actual = LocalNotification.highRisk(of: kind.category)

        #expect(actual == expected)
    }

    // "Straße" and "STRASSE" are one kind once case-folded, though lowercasing keeps them apart, so a
    // notification of one replaces the other's.
    @Test func twoSpellingsOfOneKindShareTheirNotificationsIdentifier() throws {
        let first = PainKind.other(name: try PainName("Straße pain")).category
        let second = PainKind.other(name: try PainName("STRASSE PAIN")).category
        let expected = "highRisk:strassepain"

        let actual = [LocalNotification.highRisk(of: first).identifier, LocalNotification.highRisk(of: second).identifier]

        #expect(first == second)
        #expect(actual == [expected, expected])
    }

    // The store can't be read for now and the service remembers no record of joint pain, so no model
    // of any kind is kept: keeping them would replace joint pain's record, which may say it notified.
    @Test func aKindWhoseRecordCannotBeReadKeepsNoModelOfAnyKind() async throws {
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
            try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(-86_400))).execute()
            let jointPain = MigraineEntry(start: midnight.addingTimeInterval(-2 * 86_400), kind: .jointPain(.hips))
            try await Container.migraineLogStore().append(jointPain).execute()
            let store = MockMigraineModelStore()
            given(store).models().willProduce { DeferredTask { throw MigraineModelStoreError.cannotRead }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight)
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessments<PainKind.Category>.assessed([
                PainKind.migraine.category: .insufficientData(.migraines(remaining: 4)),
                PainKind.jointPain(nil).category: .insufficientData(.migraines(remaining: 4))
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
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected: Set<PainKind.Category> = [PainKind.migraine.category]

            let sut = Container.migraineRiskService()
            _ = try await sut.assessment().execute()
            let actual = Set(try await Container.migraineModelStore().models().execute().keys)

            #expect(actual == expected)
        }
    }
}
