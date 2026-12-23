import CrashReporting
@testable import CrashReportingDrawer
import DependencyInjection
import Foundation
import Mockable
import Testing

// The model's sends through a mocked crash reporter. No test hosts a view: a send runs to its end
// with none. Main actor, as the model is.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TestCrashReportModelTests {
    @Test func aSendHandsTheReporterAnErrorNamedByItsTimeAndSaysItWasSent() async {
        await withTestContainer {
            let reporter = MockCrashReporter()
            given(reporter).sendTestError(.any).willReturn()
            Container.crashReporter.register { reporter }
            let sut = TestCrashReportModel()
            let expectedDescription = "Sentry test error 2026-12-23T15:30:00Z"
            let expected = TestCrashReportState.sent(expectedDescription)

            await sut.send(at: Date(timeIntervalSince1970: 1_798_039_800)).value

            #expect(sut.state == expected)
            verify(reporter).sendTestError(.value(expectedDescription)).called(.once)
        }
    }

    @Test func aSendWhileCrashReportingIsOffSaysItIsOff() async {
        await withTestContainer {
            let reporter = MockCrashReporter()
            given(reporter).sendTestError(.any).willThrow(CrashReportingStopped())
            Container.crashReporter.register { reporter }
            let sut = TestCrashReportModel()

            await sut.send(at: Date(timeIntervalSince1970: 1_798_039_800)).value

            #expect(sut.state == .stopped)
        }
    }

    @Test func nothingIsSentUntilAsked() {
        withTestContainer {
            let reporter = MockCrashReporter()
            Container.crashReporter.register { reporter }

            let sut = TestCrashReportModel()

            #expect(sut.state == .notSent)
            verify(reporter).sendTestError(.any).called(.never)
        }
    }
}
