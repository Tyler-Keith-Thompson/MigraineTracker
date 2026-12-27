import Afluent
import Clocks
import HealthService
import Mockable
import Testing
@testable import SettingsFeature

@Suite(.timeLimit(.minutes(1)))
struct MedicationStepTests {
    @Test(arguments: [
        (Duration.zero, true), (.milliseconds(999), true), (.seconds(1), false), (.seconds(9), false)
    ])
    func anAnswerUnderASecondCameTooSoonForAPerson(taken: Duration, tooSoon: Bool) async {
        let clock = TestClock()
        let healthService = MockHealthService()
        given(healthService).requestMedicationAuthorization().willProduce {
            DeferredTask { await clock.advance(by: taken) }.eraseToAnyUnitOfWork()
        }
        let sut = MedicationStep.asking(from: .shared(count: 2))

        let actual = await sut.outcome(healthService: healthService, clock: AnyClock(clock))

        #expect(actual == .answered(from: .shared(count: 2), tooSoon: tooSoon))
    }

    @Test(arguments: [
        (MedicationStep.noneShared, MedicationAccess.noneShared, MedicationStep.listNotShown(count: 0)),
        (.listNotShown(count: 0), .noneShared, .listNotShown(count: 0)),
        (.shared(count: 2), .shared(count: 2), .listNotShown(count: 2)),
        (.shared(count: 2), .shared(count: 3), .shared(count: 3)),
        (.shared(count: 2), .noneShared, .noneSharedAfterTap),
        (.noneShared, .shared(count: 1), .shared(count: 1)),
        (.noneShared, .unavailable, .unavailable)
    ])
    func anAnswerThatCameTooSoonMeansNoListOnlyWhenNothingChanged(
        before: MedicationStep, access: MedicationAccess, expected: MedicationStep
    ) async {
        let healthService = MockHealthService()
        given(healthService).medicationAccess().willProduce { DeferredTask { access }.eraseToAnyUnitOfWork() }
        let sut = MedicationStep.answered(from: before, tooSoon: true)

        let actual = await sut.outcome(healthService: healthService, clock: AnyClock(TestClock()))

        #expect(actual == expected)
    }

    @Test(arguments: [(true, MedicationStep.listNotShown(count: 2)), (false, .noneShared)])
    func anAccessThatCannotBeReadKeepsWhatWasSharedOnlyWhenTheListDidNotShow(tooSoon: Bool, expected: MedicationStep) async {
        let healthService = MockHealthService()
        given(healthService).medicationAccess().willProduce {
            DeferredTask { () throws -> MedicationAccess in throw HealthServiceError.cannotRead }.eraseToAnyUnitOfWork()
        }
        let sut = MedicationStep.answered(from: .shared(count: 2), tooSoon: tooSoon)

        let actual = await sut.outcome(healthService: healthService, clock: AnyClock(TestClock()))

        #expect(actual == expected)
    }

    @Test(arguments: [
        (MedicationStep.noneSharedAfterTap, MedicationStep.noneShared),
        (.listNotShown(count: 0), .noneShared),
        (.listNotShown(count: 2), .shared(count: 2)),
        (.failed(count: 0), .noneShared),
        (.failed(count: 1), .shared(count: 1)),
        (.asking(from: .shared(count: 1)), .asking(from: .shared(count: 1))),
        (.shared(count: 3), .shared(count: 3))
    ])
    func leavingThePageForgetsWhatATapEndedInAndKeepsWhatIsShared(sut: MedicationStep, expected: MedicationStep) {
        let actual = sut.withoutAnswer

        #expect(actual == expected)
    }

    @Test(arguments: [
        MedicationStep.asking(from: .shared(count: 2)), .answered(from: .shared(count: 2), tooSoon: true),
        .answered(from: .asking(from: .shared(count: 2)), tooSoon: false)
    ])
    func whileHealthIsAskedWhatIsSharedAndSaidStays(sut: MedicationStep) {
        let expectedWords = MedicationStep.shared(count: 2).words(isOn: true)

        let actualWords = sut.words(isOn: true)

        #expect(actualWords == expectedWords)
        #expect(sut.isInUse)
        #expect(sut.isBusy)
    }
}
