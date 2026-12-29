import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

@Suite struct RememberedTests {
    @Test func anEqualInputGivesTheLastOutputWithoutWorkingItOutAgain() {
        let sut = Remembered<[Int], Int>()
        var workedOut: [[Int]] = []

        let first = sut.output(of: [1, 2]) { workedOut.append($0); return $0.count }
        let second = sut.output(of: [1, 2]) { workedOut.append($0); return $0.count }

        #expect(first == 2)
        #expect(second == 2)
        #expect(workedOut == [[1, 2]])
    }

    @Test func aChangedInputIsWorkedOutAgainAndSoIsOneBeforeTheLast() {
        let sut = Remembered<[Int], Int>()
        var workedOut: [[Int]] = []

        let actual = [[1], [1, 2], [1]].map { input in
            sut.output(of: input) { workedOut.append($0); return $0.count }
        }

        #expect(actual == [1, 2, 1])
        #expect(workedOut == [[1], [1, 2], [1]])
    }
}
