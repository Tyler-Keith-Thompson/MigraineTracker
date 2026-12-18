import Afluent
import BarometerService
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import PressureHistory
import Testing
import TrainingSetModule
@testable import MigraineRiskService

// The risk service against the real history, migraine log and model store, kept in memory, with the
// wall clock and the notifications mocked, or a mocked store where a test steers a failure. Times
// count from 2026-12-16 00:00 UTC, a whole hour; the risk is asked for 20 minutes past an hour, as a
// fill would leave it. Each test takes the first risk `risks()` gives, the one worked out for the
// call, and drops the stream, which ends its task.
@Suite(.timeLimit(.minutes(1)))
struct MigraineRiskServiceTests {
    @Test func withFewerThanFiveMigrainesADropOfSixInADayIsAHighRiskTheRuleDecides() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]).execute()
            for day in 0 ..< 4 {
                let start = midnight.addingTimeInterval(Double(day - 10) * 24 * 3_600)
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected = RiskAssessment.risk(MigraineRisk(level: .high, basis: .pressureDropRule, migrainesLogged: 4))

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
        }
    }

    @Test func steadyPressureIsALowRiskTheRuleDecides() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014.5, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessment.risk(MigraineRisk(level: .low, basis: .pressureDropRule, migrainesLogged: 0))

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
        }
    }

    // The newest weather reading is from 21:00 and it is 00:20: no whole hour of the last three has one.
    @Test func noWeatherReadingInTheLastThreeHoursLeavesNoRiskToTell() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_001, unit: .hectopascals), timestamp: midnight, source: .barometer)
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessment.noRecentWeather

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
            // The model fitted for this hour is kept all the same, so the next fill needn't fit it.
            let actualKept = try await Container.migraineModelStore().model().execute()
            #expect(actualKept?.trainedThrough == midnight.addingTimeInterval(-24 * 3_600))
        }
    }

    // 02:00 is the oldest whole hour within three hours of 04:59:59, so its reading still tells.
    @Test func aWeatherReadingOfTheOldestHourWithinThreeHoursStillTells() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(2 * 3_600),
                    source: .weather
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(5 * 3_600 - 1))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessment.risk(MigraineRisk(level: .low, basis: .pressureDropRule, migrainesLogged: 0))

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
        }
    }

    @Test func aWeatherReadingOfTheHourNowTells() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(-24 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .undecided }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected = RiskLevel.high

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual?.level == expected)
        }
    }

    @Test func aHistoryThatCannotBeReadMakesTheRiskUnavailable() async throws {
        await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let history = MockPressureHistoryStore()
            given(history).entries(in: .any).willProduce { _ in DeferredTask { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessment.unavailable

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
        }
    }

    @Test func aMigraineLogThatCannotBeReadMakesTheRiskUnavailable() async throws {
        await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineModelStore.useProduction()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { migraineLog }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_379_200))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessment.unavailable

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
        }
    }

    // Twelve days of hourly weather, steady at 1015 hPa but for a fall of 6 hPa over the three hours
    // to 09:00 every other day, each followed by a migraine at 10:00: five migraines, so the model the
    // history's examples fit decides, and keeps it sealed in the store.
    @Test func withFiveMigrainesTheModelFittedToTheYearBeforeYesterdayDecidesAndIsKept() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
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
            let starts = [1, 3, 5, 7, 9].map { midnight.addingTimeInterval(Double($0 * 24 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            // 11 days and 9 hours: the last fall, at 09:00 on day 11, is the hour the risk is for.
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
                migraineStarts: starts,
                hours: trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough
            )
            let expectedPredictor = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 5)
            let features = try #require(try TrainingSet(
                entries: entries,
                migraineStarts: [],
                hours: now.addingTimeInterval(-3 * 3_600) ..< now
            ).examples.last?.features)
            let expected = RiskAssessment.risk(expectedPredictor.risk(for: features, migrainesLogged: 5))

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()
            let actualKept = try await Container.migraineModelStore().model().execute()

            #expect(actual == expected)
            #expect(actual?.level == .high)
            #expect(actualKept?.predictor == expectedPredictor)
            #expect(actualKept?.trainedThrough == trainedThrough)
            #expect(actualKept?.migrainesLogged == 5)
            #expect(actualKept?.alert == HighRiskAlert(lastLevel: .high, lastSent: nil))
        }
    }

    // A model kept this hour for the migraines logged now is used as it is: the history is read once,
    // for the features, and not for the year of examples.
    @Test func aModelKeptForThisHourAndTheseMigrainesIsNotFittedAgain() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(20 * 60)
            for day in 1 ... 6 {
                try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(Double(-day) * 24 * 3_600))).execute()
            }
            let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
            let history = MockPressureHistoryStore()
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let kept = StoredMigraineModel(
                predictor: .pressureDropRule,
                trainedThrough: midnight.addingTimeInterval(-24 * 3_600),
                migrainesLogged: 6,
                alert: HighRiskAlert(lastLevel: .low, lastSent: nil)
            )
            let store = MockMigraineModelStore()
            given(store).model().willProduce { DeferredTask { kept }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessment.risk(MigraineRisk(level: .low, basis: .pressureDropRule, migrainesLogged: 6))

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
            verify(history).entries(in: .any).called(.once)
            // Nothing changed, so nothing is written.
            verify(store).keep(.any).called(.never)
        }
    }

    // A model kept before the weather's conditions joined the features reads without its predictor:
    // fitted again, from the year of examples as well as the hour's features, though it was kept
    // this hour for these migraines, and its alert record carries over, so the alert sent an hour
    // ago still holds the next one back.
    @Test func aModelKeptWithoutAPredictorIsFittedAgainKeepingItsAlertRecord() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(20 * 60)
            for day in 1 ... 6 {
                try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(Double(-day) * 24 * 3_600))).execute()
            }
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 1_020, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(-24 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: midnight, source: .weather)
            ]
            let history = MockPressureHistoryStore()
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let alert = HighRiskAlert(lastLevel: .high, lastSent: midnight.addingTimeInterval(-3_600))
            let kept = StoredMigraineModel(
                predictor: nil,
                trainedThrough: midnight.addingTimeInterval(-24 * 3_600),
                migrainesLogged: 6,
                alert: alert
            )
            let store = MockMigraineModelStore()
            given(store).model().willProduce { DeferredTask { kept }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            // Two readings hold no hour before a migraine with a day before it, so the rule decides.
            let expectedRisk = RiskAssessment.risk(MigraineRisk(level: .high, basis: .pressureDropRule, migrainesLogged: 6))
            let expectedKept = StoredMigraineModel(
                predictor: .pressureDropRule,
                trainedThrough: midnight.addingTimeInterval(-24 * 3_600),
                migrainesLogged: 6,
                alert: alert
            )

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expectedRisk)
            verify(history).entries(in: .any).called(.exactly(2))
            verify(store).keep(.value(expectedKept)).called(.once)
            verify(notifications).post(.any).called(.never)
        }
    }

    @Test func aModelKeptForAnEarlierHourIsFittedAgainForThisOne() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)
            ]).execute()
            let kept = StoredMigraineModel(
                predictor: .pressureDropRule,
                trainedThrough: midnight.addingTimeInterval(-25 * 3_600),
                migrainesLogged: 0,
                alert: HighRiskAlert(lastLevel: .high, lastSent: midnight.addingTimeInterval(-3_600))
            )
            let store = MockMigraineModelStore()
            given(store).model().willProduce { DeferredTask { kept }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            // The alert record carries over to the model fitted again.
            let expected = StoredMigraineModel(
                predictor: .pressureDropRule,
                trainedThrough: midnight.addingTimeInterval(-24 * 3_600),
                migrainesLogged: 0,
                alert: HighRiskAlert(lastLevel: .low, lastSent: midnight.addingTimeInterval(-3_600))
            )

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(store).keep(.value(expected)).called(.once)
        }
    }

    @Test func aModelKeptForFewerMigrainesIsFittedAgain() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)
            ]).execute()
            try await Container.migraineLogStore().append(MigraineEntry(start: midnight.addingTimeInterval(-3_600))).execute()
            let kept = StoredMigraineModel(
                predictor: .pressureDropRule,
                trainedThrough: midnight.addingTimeInterval(-24 * 3_600),
                migrainesLogged: 0,
                alert: HighRiskAlert(lastLevel: .low, lastSent: nil)
            )
            let store = MockMigraineModelStore()
            given(store).model().willProduce { DeferredTask { kept }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = StoredMigraineModel(
                predictor: .pressureDropRule,
                trainedThrough: midnight.addingTimeInterval(-24 * 3_600),
                migrainesLogged: 1,
                alert: HighRiskAlert(lastLevel: .low, lastSent: nil)
            )

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(store).keep(.value(expected)).called(.once)
        }
    }

    // Seventy-five days of weather with the humidity, and a migraine every 60 hours. A model kept
    // for 29 of them weighs the pressure alone; the 30th fits it again, weighing the conditions too.
    @Test func theThirtiethMigraineFitsTheModelAgainWithTheConditions() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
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
            let starts = (0 ..< 30).map { (index: Int) -> Date in midnight.addingTimeInterval(Double(index * 60 + 10) * 3_600) }
            try await Container.pressureHistoryStore().append(readings).execute()
            for start in starts {
                try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
            }
            let now = midnight.addingTimeInterval((74 * 24 + 9) * 3_600 + 20 * 60)
            let trainedThrough = midnight.addingTimeInterval((73 * 24 + 9) * 3_600)
            let trainingSet = try TrainingSet(
                entries: readings.map(PressureHistoryEntry.reading),
                migraineStarts: starts,
                hours: trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough
            )
            let keptFor29 = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 29)
            try await Container.migraineModelStore().keep(StoredMigraineModel(
                predictor: keptFor29,
                trainedThrough: trainedThrough,
                migrainesLogged: 29,
                alert: HighRiskAlert()
            )).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: 30)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actual = try await Container.migraineModelStore().model().execute()

            #expect(actual?.predictor == expected)
            #expect(actual?.migrainesLogged == 30)
            #expect(expected != keptFor29)
        }
    }

    // A model that can't be read is fitted again, and a model that can't be kept still gives the risk.
    @Test func aStoreThatFailsStillGivesTheRisk() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)
            ]).execute()
            let store = MockMigraineModelStore()
            given(store).model().willProduce { DeferredTask { throw MigraineModelStoreError.damaged }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask { throw MigraineModelStoreError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(20 * 60))
            Container.migraineLogClock.register { clock }
            Container.migraineRiskNotifications.register { MockLocalNotifications() }
            let expected = RiskAssessment.risk(MigraineRisk(level: .low, basis: .pressureDropRule, migrainesLogged: 0))

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual == expected)
            verify(store).keep(.any).called(.once)
        }
    }

    @Test func aRiskThatTurnsHighIsNotifiedWhenThePersonAllowsIt() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected = LocalNotification(
                identifier: "highMigraineRisk",
                title: "High migraine risk",
                body: "The air pressure is changing in a way linked to migraines. The risk is high for the next 24 hours."
            )

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            verify(notifications).post(.value(expected)).called(.once)
        }
    }

    // Refusing leaves the app working: the risk shows, and nothing is posted.
    @Test func aPersonWhoRefusedNotificationsGetsTheRiskAndNoNotification() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            try await Container.pressureHistoryStore().append([
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]).execute()
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected = RiskLevel.high

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let actual = await risks.next()

            #expect(actual?.level == expected)
            verify(notifications).post(.any).called(.never)
        }
    }

    // A notification the system refuses is logged; the next turn to high tries again, a day on or not.
    @Test func aNotificationTheSystemRefusesIsNotCountedAsSent() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(24 * 3_600 + 20 * 60)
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
            given(notifications).post(.any).willProduce { _ in DeferredTask { throw LocalNotificationsError.cannotPost }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected = HighRiskAlert(lastLevel: .high, lastSent: nil)

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()
            let actual = try await Container.migraineModelStore().model().execute()?.alert

            #expect(actual == expected)
        }
    }

    // The wall clock reads a TestClock's time from 2026-12-16 00:00 UTC, so advancing the clock moves
    // the time the service reads. The risk turns high at 24:00 (a fall of 6 from 00:00), is low at
    // 26:00 (no change known), high again at 28:00 (a fall of 6 from 04:00) four hours after the first
    // notification, low at 40:00, and high at 49:00 (a fall of 6 from 25:00), a day and an hour after
    // it: two notifications, the first and the last.
    @Test func aRiskThatTurnsHighIsNotifiedAtMostOnceADay() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let testClock = TestClock()
            let start = testClock.now
            let clock = MockWallClock()
            given(clock).now.willProduce { midnight.addingTimeInterval(Double(start.duration(to: testClock.now).components.seconds)) }
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let steps: [(hour: Int, readings: [(hour: Int, hectopascals: Double)])] = [
                (24, [(0, 1_020), (24, 1_014)]),
                (26, [(26, 1_014)]),
                (28, [(4, 1_014), (28, 1_008)]),
                (40, [(40, 1_010)]),
                (49, [(25, 1_006), (49, 1_000)])
            ]
            let expectedLevels: [RiskLevel?] = [.high, .low, .high, .low, .high]
            let sut = Container.migraineRiskService()

            var actualLevels: [RiskLevel?] = []
            var hour = 0
            for step in steps {
                try await Container.pressureHistoryStore().append(step.readings.map { reading in
                    PressureReading(
                        pressure: Measurement(value: reading.hectopascals, unit: .hectopascals),
                        timestamp: midnight.addingTimeInterval(Double(reading.hour) * 3_600),
                        source: .weather
                    )
                }).execute()
                await testClock.advance(by: .seconds((step.hour - hour) * 3_600))
                hour = step.hour
                var risks = sut.risks().makeAsyncIterator()
                actualLevels.append(await risks.next()?.level)
            }

            #expect(actualLevels == expectedLevels)
            verify(notifications).post(.any).called(2)
        }
    }

    @Test func runningWorksOutTheRiskAtOnceAndAfterEachFill() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600 + 20 * 60))
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let fall = [
                PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight, source: .weather),
                PressureReading(
                    pressure: Measurement(value: 1_014, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(24 * 3_600),
                    source: .weather
                )
            ]
            let fills = PassthroughSubject<[PressureReading]>()
            let stored = fills.makeSubscription()
            let expected: [RiskAssessment] = [
                .noRecentWeather,
                .risk(MigraineRisk(level: .high, basis: .pressureDropRule, migrainesLogged: 0))
            ]
            let sut = Container.migraineRiskService()
            // A stream of its own first: its first risk is the one it asked for, and what `run` works
            // out comes after.
            var risks = sut.risks().makeAsyncIterator()
            _ = await risks.next()

            let running = Task { await sut.run(after: stored) }
            let actualFirst = await risks.next()
            try await Container.pressureHistoryStore().append(fall).execute()
            fills.send(fall)
            let actualSecond = await risks.next()
            fills.send(completion: .finished)
            await running.value

            #expect([actualFirst, actualSecond] == expected)
        }
    }

    @Test func thePermissionIsTheSystems() async throws {
        try await withTestContainer {
            Container.migraineRiskService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.migraineLogClock.register { MockWallClock() }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .undecided }.eraseToAnyUnitOfWork() }
            given(notifications).requestPermission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            let expected: [NotificationPermission] = [.undecided, .allowed]

            let sut = Container.migraineRiskService()
            let actual = [
                try await sut.notificationPermission().execute(),
                try await sut.requestNotificationPermission().execute()
            ]

            #expect(actual == expected)
        }
    }
}
