import Afluent
import BarometerService
import Clocks
import DependencyInjection
import Foundation
import HistoryBackfill
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import Synchronization
import Testing
@testable import SiriIntents

// The answer about the risk, from a risk service that gives each assessment by hand. The history holds this
// hour's weather unless a test says otherwise. Now is 2026-12-16 15:30 UTC, 1_797_435_000.
@Suite(.timeLimit(.minutes(1)))
struct RiskAnswerTests {
    /// A main kind and its risk, and what Siri says of it.
    struct Answer: Sendable {
        let kind: PainKind
        let assessment: RiskAssessment
        let sentence: String
    }

    private static let answers = [
        Answer(
            kind: .migraine,
            assessment: .risk(MigraineRisk(probability: 0.8, median: 0.8, interval: 0.8 ... 0.8, usualProbability: 0.4, migrainesLogged: 7)),
            sentence: "High migraine risk for the next 24 hours. Not enough logging yet to compare with your migraine days."
        ),
        Answer(
            kind: .jointPain(.knees),
            assessment: .risk(MigraineRisk(probability: 0.1, median: 0.1, interval: 0.1 ... 0.1, usualProbability: 0.4, migrainesLogged: 5)),
            sentence: "Low joint pain risk for the next 24 hours. Not enough logging yet to compare with your joint pain days."
        ),
        Answer(
            kind: .headache,
            assessment: .insufficientData(.migraines(remaining: 1)),
            sentence: "Log your first headache and Headfront will start estimating your risk."
        ),
        Answer(
            kind: .migraine,
            assessment: .insufficientData(.loggingTooRecent),
            sentence: "Migraine risk. Headfront will start estimating your risk a day after you started logging."
        ),
        Answer(
            kind: .migraine,
            assessment: .insufficientData(.migraineHours),
            sentence: "Migraine risk. Headfront will start estimating your risk once it has 24 hours of weather "
                + "from the days before your migraines."
        ),
        Answer(
            kind: .migraine,
            assessment: .noRecentWeather,
            sentence: "Migraine risk. It shows once weather data for the last 3 hours is in."
        ),
        Answer(
            kind: .migraine,
            assessment: .unavailable,
            sentence: "Migraine risk. The risk couldn't be worked out. It tries again when new weather data comes in."
        )
    ]

    @Test(arguments: answers)
    func theMainKindsRiskIsSaidOrWhatItWaitsFor(expected: Answer) async throws {
        try await withTestContainer {
            let risks = RiskAssessments.assessed([
                expected.kind.category: expected.assessment,
                PainKind.backPain.category: .noRecentWeather
            ])
            let service = MockMigraineRiskService()
            given(service).assessment().willProduce { DeferredTask { risks }.eraseToAnyUnitOfWork() }
            Container.migraineRiskService.register { service }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(expected.kind)
            Container.mainPainKindPreference.register { mainKind }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unit }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.riskAnswer.useProduction()
            Container.currentHourWeather.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_435_000)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask {
                    [PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: now, source: .weather)]
                }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            Container.weatherFill.register { MockWeatherFill() }

            let actual = try await Container.riskAnswer().sentence(locale: Locale(identifier: "en_US"))

            #expect(actual == expected.sentence)
        }
    }

    // The clock's sleeps end at once, so the limit passes while the service works. The work isn't
    // cancelled with the wait: it ends, for the service to keep. The service has worked none out before.
    @Test func aRiskThatTakesTooLongIsSaidToBeAndGoesOn() async throws {
        try await withTestContainer {
            let mayEnd = SingleValueSubject<Void>()
            let endedCancelled = SingleValueSubject<Bool>()
            let service = MockMigraineRiskService()
            given(service).assessment().willProduce {
                DeferredTask {
                    try await mayEnd.execute()
                    try endedCancelled.send(Task.isCancelled)
                    return RiskAssessments<PainKind.Category>.unavailable
                }.eraseToAnyUnitOfWork()
            }
            given(service).lastRisk(of: .any).willReturn(nil)
            Container.migraineRiskService.register { service }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.headache)
            Container.mainPainKindPreference.register { mainKind }
            Container.pressureUnitPreference.register { MockPressureUnitPreference() }
            Container.siriIntentsClock.register { AnyClock(ImmediateClock()) }
            Container.riskAnswer.useProduction()
            Container.currentHourWeather.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_435_000)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask {
                    [PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: now, source: .weather)]
                }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            Container.weatherFill.register { MockWeatherFill() }
            let expected = "Working out your headache risk is taking longer than usual. Ask again in a moment, or open Headfront."

            let actual = try await Container.riskAnswer().sentence(locale: Locale(identifier: "en_US"))
            try mayEnd.send()

            #expect(actual == expected)
            #expect(try await endedCancelled.execute() == false)
        }
    }

    @Test func aCancelledQuestionThrowsCancellation() async throws {
        await withTestContainer {
            let never = SingleValueSubject<RiskAssessments<PainKind.Category>>()
            let service = MockMigraineRiskService()
            given(service).assessment().willProduce { never.eraseToAnyUnitOfWork() }
            Container.migraineRiskService.register { service }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            Container.pressureUnitPreference.register { MockPressureUnitPreference() }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.riskAnswer.useProduction()
            Container.currentHourWeather.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_435_000)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask {
                    [PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: now, source: .weather)]
                }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            Container.weatherFill.register { MockWeatherFill() }
            let sut = Container.riskAnswer()

            let asking = Task { try await sut.sentence(locale: Locale(identifier: "en_US")) }
            asking.cancel()

            await #expect(throws: CancellationError.self) { try await asking.value }
        }
    }

    private static let high = "High migraine risk"
    private static let why = "Not enough logging yet to compare with your migraine days."
    private static let tooLong = "Working out your migraine risk is taking longer than usual. Ask again in a moment, or open Headfront."

    // The clock's sleeps end at once, so the limit passes: a risk of the current hour is told as one worked
    // out now, an older one with its age, and one over three hours old, or from after now, not at all.
    @Test(arguments: [
        (1_797_435_000, 0, "\(high) for the next 24 hours. \(why)"),
        (1_797_435_000, 1_800, "\(high) for the next 24 hours. \(why)"),
        (1_797_435_000, 1_801, "This was worked out 30 minutes ago. \(high) for the 24 hours after that. \(why)"),
        (1_797_433_210, 30, "This was worked out 1 minute ago. \(high) for the 24 hours after that. \(why)"),
        (1_797_435_000, 7_199, "This was worked out 1 hour ago. \(high) for the 24 hours after that. \(why)"),
        (1_797_435_000, 10_800, "This was worked out 3 hours ago. \(high) for the 24 hours after that. \(why)"),
        (1_797_435_000, 10_801, tooLong),
        (1_797_435_000, -1, tooLong)
    ])
    func aRiskThatTakesTooLongIsTheLastOneWorkedOutWhileRecent(now: TimeInterval, ago: TimeInterval, expected: String) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: now)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask {
                    [PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: now, source: .weather)]
                }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            Container.weatherFill.register { MockWeatherFill() }
            let never = SingleValueSubject<RiskAssessments<PainKind.Category>>()
            let last = WorkedOutRisk(
                risk: MigraineRisk(probability: 0.8, median: 0.8, interval: 0.8 ... 0.8, usualProbability: 0.4, migrainesLogged: 7),
                workedOutAt: now.addingTimeInterval(-ago)
            )
            let service = MockMigraineRiskService()
            given(service).assessment().willProduce { never.eraseToAnyUnitOfWork() }
            given(service).lastRisk(of: .value(PainKind.migraine.category)).willReturn(last)
            Container.migraineRiskService.register { service }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            Container.pressureUnitPreference.register { unit }
            Container.siriIntentsClock.register { AnyClock(ImmediateClock()) }
            Container.currentHourWeather.useProduction()
            Container.riskAnswer.useProduction()

            let actual = try await Container.riskAnswer().sentence(locale: Locale(identifier: "en_US"))

            #expect(actual == expected)
        }
    }

    // The history's newest weather is of the hour before. The service gives a risk only once the fill has
    // ended, as it would find no recent weather before.
    @Test func withoutThisHoursWeatherItIsFilledBeforeTheRiskIsWorkedOut() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_000)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append([PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: Date(timeIntervalSince1970: 1_797_429_600), source: .weather
            )]).execute()
            let isFilled = Mutex(false)
            let fill = MockWeatherFill()
            given(fill).fill(until: .value(now)).willProduce { _ in
                DeferredTask {
                    isFilled.withLock { $0 = true }
                    return WeatherFillResult.filled(hours: 1)
                }.eraseToAnyUnitOfWork()
            }
            Container.weatherFill.register { fill }
            let risk = MigraineRisk(probability: 0.8, median: 0.8, interval: 0.8 ... 0.8, usualProbability: 0.4, migrainesLogged: 7)
            let service = MockMigraineRiskService()
            given(service).assessment().willProduce {
                DeferredTask {
                    RiskAssessments<PainKind.Category>.assessed([
                        PainKind.migraine.category: isFilled.withLock(\.self) ? .risk(risk) : .noRecentWeather
                    ])
                }.eraseToAnyUnitOfWork()
            }
            Container.migraineRiskService.register { service }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            Container.pressureUnitPreference.register { unit }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.currentHourWeather.useProduction()
            Container.riskAnswer.useProduction()

            let actual = try await Container.riskAnswer().sentence(locale: Locale(identifier: "en_US"))

            #expect(actual == "High migraine risk for the next 24 hours. Not enough logging yet to compare with your migraine days.")
            verify(fill).fill(until: .any).called(.once)
        }
    }

    // As before the device's first unlock: there is nothing to fill, and the service says why.
    @Test func aHistoryThatCannotBeReadIsNotFilled() async throws {
        try await withTestContainer {
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_435_000))
            Container.migraineLogClock.register { wallClock }
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask { throw PressureHistoryError.dataKeyUnavailable }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }
            let fill = MockWeatherFill()
            Container.weatherFill.register { fill }
            let service = MockMigraineRiskService()
            given(service).assessment().willProduce {
                DeferredTask { RiskAssessments<PainKind.Category>.unavailable }.eraseToAnyUnitOfWork()
            }
            Container.migraineRiskService.register { service }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            let unit = MockPressureUnitPreference()
            given(unit).unit.willReturn(.hectopascals)
            Container.pressureUnitPreference.register { unit }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.currentHourWeather.useProduction()
            Container.riskAnswer.useProduction()

            let actual = try await Container.riskAnswer().sentence(locale: Locale(identifier: "en_US"))

            #expect(actual == "Migraine risk. The risk couldn't be worked out. It tries again when new weather data comes in.")
            verify(fill).fill(until: .any).called(.never)
        }
    }
}
