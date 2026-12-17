import Afluent
import AfluentTesting
import Clocks
import Foundation
import Testing
import WatchTransfer

// The gate every transfer waits on, which the WatchConnectivity session moves as activation ends,
// fails, or starts again. That a wait hasn't passed is shown by a timeout on a test clock: the test
// waits until the timeout sleeps on the clock, then advances it past the timeout, and the wait times
// out only if it was still waiting.
@Suite(.timeLimit(.minutes(1)))
struct ActivationGateTests {
    @Test func aWaitWhileTheSessionActivatesDoesNotPass() async throws {
        let clock = TestClock()
        let sut = ActivationGate()

        let waiting = Task { try await sut.passage().timeout(.seconds(1), clock: clock).execute() }
        try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
        await clock.advance(by: .seconds(1))

        await #expect(throws: TimeoutError.self) {
            try await waiting.value
        }
    }

    @Test func aWaitPassesOnceTheSessionActivates() async throws {
        let sut = ActivationGate()

        let waiting = Task { try await sut.passage().execute() }
        sut.set(.activated)

        try await waiting.value
    }

    @Test func aWaitAfterActivationPassesAtOnce() async throws {
        let sut = ActivationGate()

        sut.set(.activated)

        try await sut.passage().execute()
    }

    @Test(arguments: [WatchSessionError.notActivated, .unsupported])
    func aWaitThrowsWhyActivationFailed(_ expected: WatchSessionError) async {
        let sut = ActivationGate()

        sut.set(.failed(expected))

        await #expect(throws: expected) {
            try await sut.passage().execute()
        }
    }

    @Test func aWaitAlreadyWaitingThrowsWhenActivationFails() async {
        let sut = ActivationGate()

        let waiting = Task { try await sut.passage().execute() }
        sut.set(.failed(.notActivated))

        await #expect(throws: WatchSessionError.notActivated) {
            try await waiting.value
        }
    }

    @Test func aLaterSuccessfulActivationReopensTheGateAfterAFailedOne() async throws {
        let sut = ActivationGate()

        sut.set(.failed(.notActivated))
        sut.set(.activated)

        try await sut.passage().execute()
    }

    @Test func aWaitWhileTheSessionActivatesAgainDoesNotPassUntilThatActivationEnds() async throws {
        let clock = TestClock()
        let sut = ActivationGate()
        sut.set(.activated)
        sut.set(.activating)

        let waiting = Task { try await sut.passage().timeout(.seconds(1), clock: clock).execute() }
        try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
        await clock.advance(by: .seconds(1))

        await #expect(throws: TimeoutError.self) {
            try await waiting.value
        }
    }

    @Test func cancellingOneWaitEndsNoOther() async throws {
        let sut = ActivationGate()
        let cancelled = Task { try await sut.passage().execute() }
        let other = Task { try await sut.passage().execute() }

        cancelled.cancel()
        let cancelledResult = await cancelled.result
        sut.set(.activated)
        try await other.value

        #expect(throws: CancellationError.self) {
            try cancelledResult.get()
        }
    }
}
