import CrashReporting
import DependencyInjection
import Foundation
import Observation

// The send lives here rather than in the view's action, so closing the drawer mid-send doesn't drop
// what it says. Main actor, as the drawer and its views are.
/// What the Send a test crash report entry last did.
@MainActor
@Observable
final class TestCrashReportModel {
    /// Where the last send stands.
    private(set) var state = TestCrashReportState.notSent

    @ConstructorInjected(Container.crashReporter) @ObservationIgnored private var reporter: CrashReporter
    /// The send under way, if any.
    @ObservationIgnored private var job: Task<Void, Never>?

    /// Sends a non-fatal error, `Sentry test error <date in ISO 8601>`, unless a send is under way.
    ///
    /// ``state`` is ``TestCrashReportState/sending`` until it ends, then
    /// ``TestCrashReportState/sent(_:)`` with the error's words, or ``TestCrashReportState/stopped``
    /// when crash reporting isn't running.
    ///
    /// - Parameter date: When it is sent, which names it, so it can be found in Sentry.
    /// - Returns: The send under way: this one, or the one already running, which this call leaves
    ///   alone.
    @discardableResult
    func send(at date: Date) -> Task<Void, Never> {
        if let job {
            return job
        }
        state = .sending
        let description = "Sentry test error \(date.ISO8601Format())"
        let job = Task { [reporter] in
            do {
                try await reporter.sendTestError(description)
                state = .sent(description)
            } catch {
                state = .stopped
            }
            self.job = nil
        }
        self.job = job
        return job
    }
}

/// What the Send a test crash report entry shows.
enum TestCrashReportState: Hashable {
    case notSent
    case sending
    /// Handed to Sentry's SDK, which sends it: the error's words.
    case sent(String)
    /// Crash reporting isn't running, as the person hasn't opted in to sharing usage.
    case stopped
}
