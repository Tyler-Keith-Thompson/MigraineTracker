import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Telemetry
import Testing

@Suite
struct ErrorCaseTests {
    enum FetchError: Error {
        case transportFailed
        case rejected(reason: String)
        case refused(String, code: Int)
    }

    enum DescribedError: Error, CustomStringConvertible {
        case failed

        var description: String { "failed for 29.92 inHg" }
    }

    enum DebugDescribedError: Error, CustomDebugStringConvertible {
        case failed

        var debugDescription: String { "failed at 37.33, -122.03" }
    }

    struct PlainError: Error {
        let message: String
    }

    enum SyncProblem {
        case offline
    }

    @Test func aCaseWithoutAPayloadIsNamedByItsTypeAndCase() {
        let expected = "FetchError.transportFailed"

        let actual = ErrorCase.name(of: FetchError.transportFailed)

        #expect(actual == expected)
    }

    @Test func aCaseWithAPayloadIsNamedByItsTypeAndCaseAndLeavesThePayloadOut() {
        let expected = ["FetchError.rejected", "FetchError.refused"]

        let actual = [
            ErrorCase.name(of: FetchError.rejected(reason: "Migraine at 3 AM")),
            ErrorCase.name(of: FetchError.refused("37.33, -122.03", code: 7))
        ]

        #expect(actual == expected)
    }

    @Test func anEnumThatDescribesItselfIsNamedByItsTypeAlone() {
        let expected = ["DescribedError", "DebugDescribedError"]

        let actual = [ErrorCase.name(of: DescribedError.failed), ErrorCase.name(of: DebugDescribedError.failed)]

        #expect(actual == expected)
    }

    @Test func anErrorThatIsntAnEnumIsNamedByItsTypeAlone() {
        let expected = ["PlainError", "CancellationError"]

        let actual = [ErrorCase.name(of: PlainError(message: "Headache at home")), ErrorCase.name(of: CancellationError())]

        #expect(actual == expected)
    }

    @Test func aReasonThatIsntAnErrorIsNamedTheSameWay() {
        let expected = "SyncProblem.offline"

        let actual = ErrorCase.name(of: SyncProblem.offline)

        #expect(actual == expected)
    }

    // Against a naive reference: whatever a payload holds, the name is the type and case alone.
    @Test(.tags(.randomized))
    func noPayloadEverReachesTheName() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let characters = Array("abcdefghijklmnopqrstuvwxyz0123456789 .,:-_/é😀")
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let length = generator.integer(in: 0 ... 24)
            let payload = "PAYLOAD#" + String((0 ..< length).map { _ in characters[generator.integer(in: 0 ... characters.count - 1)] })
            let code = generator.integer(in: -1_000 ... 1_000)
            let errors: [(FetchError, String)] = [
                (.rejected(reason: payload), "FetchError.rejected"),
                (.refused(payload, code: code), "FetchError.refused")
            ]

            for (error, expected) in errors {
                let actual = ErrorCase.name(of: error)

                #expect(actual == expected)
                #expect(!actual.contains("PAYLOAD#"))
            }
        }
    }
}
