import HealthTimelineModule
import Testing
@testable import AllWeatherChart

// The words by themselves; HistoryViewHealthLegendTests has them on the screen.
@Suite struct HealthLegendWordsTests {
    @Test func theUsualIsTheOneTheTimelineWorksOut() {
        #expect(HealthTimeline.usualDays == 30)
        #expect(HealthTimeline.wellBelowUsualShare == 0.8)
    }

    @Test(arguments: [HealthTimeline.Grain.day, .week], [false, true])
    func nothingSaysWhatIsNormalOrWhatToDo(grain: HealthTimeline.Grain, logHoldsOtherKinds: Bool) {
        let judging = [
            "normal", "healthy", "good", "bad", "poor", "should", "doctor", "cause", "trigger", "risk", "too low", "too high", "\u{2014}"
        ]

        let sut = HealthLegendWords(
            quantities: [.sleep, .heartRateVariability], grain: grain, holdsUsual: true, logHoldsOtherKinds: logHoldsOtherKinds
        )
        let lines = sut.quantities.flatMap(sut.marks) + sut.usual + [sut.touch, sut.reason, sut.buttonLabel]
        let actual = judging.filter { word in lines.contains { $0.lowercased().contains(word) } }

        #expect(actual.isEmpty)
    }

    @Test func theReasonNamesPainOnceTheLogHoldsAnotherKind() {
        let sut = HealthLegendWords(quantities: [.sleep], grain: .day, holdsUsual: false, logHoldsOtherKinds: true)

        #expect(sut.reason == "Here to compare with weather and pain.")
    }
}
