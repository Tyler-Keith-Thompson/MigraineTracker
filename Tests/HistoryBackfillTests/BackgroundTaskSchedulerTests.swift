import Foundation
import Testing
@testable import HistoryBackfill

// The production scheduler, as far as a test can reach it: in the simulator, BGTaskScheduler
// refuses every request (it has no background refresh), and on the Mac there is none to ask.
// Registering is left out on iOS: BGTaskScheduler stops the process for an identifier the test
// host's Info.plist doesn't permit.
@Suite
struct BackgroundTaskSchedulerTests {
    @Test func aRefreshTheSystemRefusesThrowsNotScheduled() {
        let sut = _BackgroundTaskScheduler()

        #expect(throws: BackgroundRefreshError.notScheduled) {
            try sut.submit("io.github.example.weatherfill", after: .seconds(3_600))
        }
    }

    #if !os(iOS)
        @Test func withoutBackgroundRefreshNothingRegisters() {
            let sut = _BackgroundTaskScheduler()

            let actual = sut.register("io.github.example.weatherfill") { _ in }

            #expect(!actual)
        }
    #endif
}
