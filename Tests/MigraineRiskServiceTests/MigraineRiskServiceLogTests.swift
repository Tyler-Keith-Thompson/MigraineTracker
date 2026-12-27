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
import Synchronization
import Testing
import TrainingSetModule
import WatchMovement
import WeatherHistory
@testable import MigraineRiskService

// What the person logged, as the risk reads it: the real service with the log, the history and the
// model store mocked. Times count from 2026-12-16 00:00 UTC.
@Suite(.timeLimit(.minutes(3)))
struct MigraineRiskServiceLogTests {
    // A model kept this hour that weighs a headache in the last day (1) and how lately it came (2),
    // over an intercept of -2: at 00:20, a headache logged at 00:10 for 00:10 is 1 and 2 to the power
    // of -1/36, though the features' whole hour, 00:00, comes before it. Without it both are 0.
    @Test(arguments: [(true, 1 + 2 * exp2(-1.0 / 36) - 2), (false, -2)])
    func aHeadacheLoggedMinutesAgoCountsInTheMigrainesRiskAtOnce(logsHeadache: Bool, expectedLogOdds: Double) async throws {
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
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(20 * 60)
            let model = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "means": [Double](repeating: 0, count: 215),
                "deviations": [Double](repeating: 1, count: 215),
                "varies": (0 ..< 430).map { $0 == 194 || $0 == 196 },
                "weights": [1.0, 2, -2],
                "precision": [100.0, 0, 100, 0, 0, 100],
                "usualProbability": 0.1
            ] as [String: Any]))
            let migraines = (1 ... 6).map { MigraineEntry(start: midnight.addingTimeInterval(Double(-$0) * 24 * 3_600)) }
            let headache = MigraineEntry(start: midnight.addingTimeInterval(10 * 60), kind: .headache)
            let logged = logsHeadache ? migraines + [headache] : migraines
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { logged }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let kept = StoredMigraineModel(
                predictor: .bayesianLogisticRegression(model),
                trainedThrough: midnight.addingTimeInterval(-24 * 3_600),
                migrainesLogged: 6,
                alert: HighRiskAlert(lastLevel: .high, sentThisSpell: true, lastSent: midnight, lastMatched: false)
            )
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce { DeferredTask { [PainKind.migraine.category: kept] }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let expected = 1 / (1 + exp(-expectedLogOdds))

            let sut = Container.migraineRiskService()
            var risks = sut.risks().makeAsyncIterator()
            let assessments = await risks.next()

            guard case .risk(let actual) = assessments?.assessment(of: PainKind.migraine.category) else {
                Issue.record("Expected a risk, got \(String(describing: assessments))")
                return
            }
            // The weights are known to within a hundredth, which draws the mean a little to a half.
            #expect(abs(actual.probability - expected) < 1e-3)
        }
    }

    // The model kept was fitted this hour to the six migraines the log holds, so none is fitted, and the
    // answers, which only a fit weighs its hours by, stay in the store.
    @Test func nothingReadsTheNoAnswersWhileTheModelKeptIsCurrent() async throws {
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
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval(20 * 60)
            let model = try JSONDecoder().decode(BayesianLogisticRegression.self, from: JSONSerialization.data(withJSONObject: [
                "means": [Double](repeating: 0, count: 215),
                "deviations": [Double](repeating: 1, count: 215),
                "varies": (0 ..< 430).map { $0 == 194 || $0 == 196 },
                "weights": [1.0, 2, -2],
                "precision": [100.0, 0, 100, 0, 0, 100],
                "usualProbability": 0.1
            ] as [String: Any]))
            let migraines = (1 ... 6).map { MigraineEntry(start: midnight.addingTimeInterval(Double(-$0) * 24 * 3_600)) }
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { migraines }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let readings = [PressureReading(pressure: Measurement(value: 1_014, unit: .hectopascals), timestamp: midnight, source: .weather)]
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { _ in DeferredTask { readings.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let kept = StoredMigraineModel(
                predictor: .bayesianLogisticRegression(model),
                trainedThrough: midnight.addingTimeInterval(-24 * 3_600),
                migrainesLogged: 6,
                alert: HighRiskAlert(lastLevel: .high, sentThisSpell: true, lastSent: midnight, lastMatched: false)
            )
            let store = MockMigraineModelStore()
            given(store).negativeAnswers().willProduce { DeferredTask { [:] }.eraseToAnyUnitOfWork() }
            given(store).models().willProduce { DeferredTask { [PainKind.migraine.category: kept] }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }

            let sut = Container.migraineRiskService()
            let actual = try await sut.assessment().execute()

            #expect(actual.assessment(of: PainKind.migraine.category).level != nil)
            verify(store).negativeAnswers().called(.never)
        }
    }

    /// What the store gives when asked for the No answers.
    enum AnswersRead: CaseIterable {
        case answers
        case failureForNow
        case lostForGood
        case cancellation
    }

    // Twenty-four days of hourly weather, five migraines and a headache, and a No to a question about a
    // migraine and one about a headache on days 12 and 14. The migraine's model counts the hours before
    // its own No for more. Answers that can't be read for now are left out of the risk, and no model
    // fitted without them is kept, so a second risk in the same hour reads them again; ones that never
    // can be are none, and settle it. A cancelled read stops the risk. Each risk reads them once for
    // both kinds.
    @Test(arguments: AnswersRead.allCases)
    func theNoAnswersWeighTheHoursBeforeThemAndAFailedReadLeavesThemOut(read: AnswersRead) async throws {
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
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let now = midnight.addingTimeInterval((23 * 24 + 9) * 3_600 + 20 * 60)
            let readings = (0 ..< 24 * 24).map { (hour: Int) -> PressureReading in
                PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                )
            }
            let entries = readings.map(PressureHistoryEntry.reading)
            let history = MockPressureHistoryStore()
            given(history).revision.willReturn(0)
            given(history).entries(in: .any).willProduce { interval in
                DeferredTask { entries.filter { interval.contains($0.timestamp) } }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            let starts = [1, 3, 5, 7, 9].map { midnight.addingTimeInterval(Double($0 * 24 + 10) * 3_600) }
            let headacheStart = midnight.addingTimeInterval((4 * 24 + 10) * 3_600)
            let logged = starts.map { MigraineEntry(start: $0) } + [MigraineEntry(start: headacheStart, kind: .headache)]
            let log = MockMigraineLogStore()
            given(log).revision.willReturn(1)
            given(log).entries(in: .any).willProduce { _ in DeferredTask { logged }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let migraineNo = midnight.addingTimeInterval((12 * 24 + 10) * 3_600)
            let headacheNo = midnight.addingTimeInterval((14 * 24 + 10) * 3_600)
            let store = MockMigraineModelStore()
            let kept = Mutex<[PainKind.Category: StoredMigraineModel]>([:])
            given(store).negativeAnswers().willProduce {
                DeferredTask {
                    switch read {
                    case .answers: return [PainKind.migraine.category: [migraineNo], PainKind.headache.category: [headacheNo]]
                    case .failureForNow: throw MigraineModelStoreError.cannotRead
                    case .lostForGood: throw MigraineModelStoreError.damaged
                    case .cancellation: throw CancellationError()
                    }
                }.eraseToAnyUnitOfWork()
            }
            given(store).models().willProduce { DeferredTask { [PainKind.Category: StoredMigraineModel]() }.eraseToAnyUnitOfWork() }
            given(store).keep(.any).willProduce { models in DeferredTask { kept.withLock { $0 = models } }.eraseToAnyUnitOfWork() }
            Container.migraineModelStore.register { store }
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            Container.migraineLogClock.register { clock }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let trainedThrough = midnight.addingTimeInterval((22 * 24 + 9) * 3_600)
            func predictor(denials: [Date], answers: [Date]) throws -> MigrainePredictor {
                MigrainePredictor(
                    examples: try TrainingSet(
                        entries: entries,
                        migraineStarts: starts,
                        hours: trainedThrough.addingTimeInterval(-365 * 24 * 3_600) ..< trainedThrough,
                        log: PainLog(
                            entries: starts.map { PainLog.Entry(start: $0, kind: .migraine, isOwnKind: true) }
                                + [PainLog.Entry(start: headacheStart, kind: .headache, isOwnKind: false)],
                            ownKind: .migraine,
                            loggingStart: starts[0],
                            ownKindDenials: denials,
                            answers: answers
                        )
                    ).examples,
                    migrainesLogged: 5,
                    loggingStart: starts[0]
                )
            }
            let withAnswers = try predictor(denials: [migraineNo], answers: [migraineNo, headacheNo])
            let without = try predictor(denials: [], answers: [])
            let expected: MigrainePredictor? = switch read {
            case .answers: withAnswers
            case .lostForGood: without
            case .failureForNow, .cancellation: nil
            }
            let expectedReads = read == .answers || read == .lostForGood ? 1 : 2

            let sut = Container.migraineRiskService()
            let assessments = try await sut.assessment().execute()
            let actual = kept.withLock { $0[PainKind.migraine.category]?.predictor }

            #expect(actual == expected)
            #expect(withAnswers != without)
            #expect((assessments.assessment(of: PainKind.migraine.category).level == nil) == (read == .cancellation))

            _ = try await sut.assessment().execute()
            verify(store).negativeAnswers().called(.exactly(expectedReads))
        }
    }
}
