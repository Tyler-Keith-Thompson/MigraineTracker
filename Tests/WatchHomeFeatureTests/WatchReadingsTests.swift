import Afluent
import BarometerService
import Foundation
import MigraineLog
import Mockable
import Testing
import WatchTransfer
@testable import WatchHomeFeature

// The watch screen sets its state in `show`, and SwiftUI reads it on the main thread, so `show` must
// run on the actor the readings were run from. `show` is synchronous, so `Thread.isMainThread` is
// available in it.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct WatchReadingsTests {
    @Test("Run from the main actor, every state is shown on the main thread")
    func everyStateIsShownOnTheMainThread() async throws {
        let hour = Date(timeIntervalSince1970: 1_797_349_200)
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: hour,
            source: .barometer
        )
        let report = PressureReport(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: hour,
            threeHourChange: nil,
            unit: .hectopascals
        )
        let recorder = MockBarometerRecorder()
        given(recorder).record(.any).willReturn()
        let clock = MockWallClock()
        given(clock).now.willReturn(hour)
        let sut = WatchReadings(
            readings: PressureReadings { $0.yield(reading) },
            reports: AsyncStream { $0.yield(report) },
            recorder: recorder,
            clock: clock
        )
        let bothShown = SingleValueSubject<Void>()
        let expected: Set<Bool> = [true]
        var actual: Set<Bool> = []
        var shown = 0

        let run = Task {
            await sut.run { _ in
                actual.insert(Thread.isMainThread)
                shown += 1
                if shown == 2 { _ = try? bothShown.send() }
            }
        }
        try await bothShown.execute()
        run.cancel()
        await run.value

        #expect(actual == expected)
    }
}
