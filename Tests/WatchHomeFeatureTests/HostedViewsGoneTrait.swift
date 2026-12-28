#if os(watchOS)
import Foundation
import Testing

/// Ends each test only once the views it hosted, and any sheet over them, have left the screen.
///
/// A sheet takes about a second to come or go. One a test left on its way would meet the next test's,
/// and watchOS can then leave a sheet over the screen for good, where no view a test hosts ever shows.
struct HostedViewsGoneTrait: SuiteTrait, TestTrait, TestScoping {
    let isRecursive = true

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        // Without a test case, this is the suite's own scope, which hosts nothing.
        guard testCase != nil else { return try await function() }
        let result: Result<Void, any Error>
        do { result = .success(try await function()) } catch { result = .failure(error) }
        await hostedViewsGone()
        try result.get()
    }

    // The names are HostedViews' (tools/apple_simulator/test_host), in the host app, which a test can't
    // import.
    @MainActor private func hostedViewsGone() async {
        let (gone, sendGone) = AsyncStream<Void>.makeStream()
        let observer = NotificationCenter.default.addObserver(forName: Notification.Name("hostedViewsGone"), object: nil, queue: nil) { _ in
            sendGone.finish()
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        NotificationCenter.default.post(name: Notification.Name("awaitHostedViewsGone"), object: nil)
        for await _ in gone {}
    }
}

extension Trait where Self == HostedViewsGoneTrait {
    static var hostedViewsGone: Self { Self() }
}
#endif
