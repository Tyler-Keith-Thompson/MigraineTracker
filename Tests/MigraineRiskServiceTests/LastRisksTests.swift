import Foundation
import MigraineLog
import MigrainePrediction
import Testing
@testable import MigraineRiskService

// Which risk is the last of a kind as the service works out one after another.
@Suite
struct LastRisksTests {
    @Test func eachKindsLastRiskIsGivenWithWhenItWasWorkedOut() {
        let first = Date(timeIntervalSince1970: 1_797_435_000)
        let second = first.addingTimeInterval(600)
        let earlier = MigraineRisk(probability: 0.1, median: 0.1, interval: 0.1 ... 0.1, usualProbability: 0.4, migrainesLogged: 5)
        let later = MigraineRisk(probability: 0.8, median: 0.8, interval: 0.8 ... 0.8, usualProbability: 0.4, migrainesLogged: 6)
        let sut = LastRisks()

        sut.record(.assessed([PainKind.migraine.category: .risk(earlier), PainKind.headache.category: .risk(earlier)]), at: first)
        sut.record(.assessed([PainKind.migraine.category: .risk(later), PainKind.headache.category: .risk(earlier)]), at: second)

        #expect(sut[PainKind.migraine.category] == WorkedOutRisk(risk: later, workedOutAt: second))
        #expect(sut[PainKind.headache.category] == WorkedOutRisk(risk: earlier, workedOutAt: second))
        #expect(sut[PainKind.backPain.category] == nil)
    }

    @Test(arguments: [
        RiskAssessments<PainKind.Category>.unavailable,
        .assessed([PainKind.migraine.category: .unavailable]),
        .assessed([PainKind.migraine.category: .noRecentWeather])
    ])
    func aRiskThatCouldNotBeWorkedOutLeavesTheOneBefore(assessments: RiskAssessments<PainKind.Category>) {
        let date = Date(timeIntervalSince1970: 1_797_435_000)
        let risk = MigraineRisk(probability: 0.8, median: 0.8, interval: 0.8 ... 0.8, usualProbability: 0.4, migrainesLogged: 6)
        let sut = LastRisks()
        sut.record(.assessed([PainKind.migraine.category: .risk(risk)]), at: date)

        sut.record(assessments, at: date.addingTimeInterval(600))

        #expect(sut[PainKind.migraine.category] == WorkedOutRisk(risk: risk, workedOutAt: date))
    }

    // Its entries deleted, or too few hours left to fit a model.
    @Test(arguments: [
        RiskAssessments<PainKind.Category>.assessed([:]),
        .assessed([PainKind.migraine.category: .insufficientData(.migraineHours)])
    ])
    func aKindWithNoRiskToTellAnyMoreHasNoLastOne(assessments: RiskAssessments<PainKind.Category>) {
        let date = Date(timeIntervalSince1970: 1_797_435_000)
        let risk = MigraineRisk(probability: 0.8, median: 0.8, interval: 0.8 ... 0.8, usualProbability: 0.4, migrainesLogged: 6)
        let sut = LastRisks()
        sut.record(.assessed([PainKind.migraine.category: .risk(risk)]), at: date)

        sut.record(assessments, at: date.addingTimeInterval(600))

        #expect(sut[PainKind.migraine.category] == nil)
    }
}
