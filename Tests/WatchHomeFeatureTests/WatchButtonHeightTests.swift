// ViewInspector hosts views on watchOS through the host app's root view (tools/watchos:test_host),
// which only the watch simulator has: these run there alone (HOSTED_SIMULATOR_TESTS).
#if os(watchOS)
import SwiftUI
import Testing
import ViewInspector
@testable import WatchHomeFeature

// Each of the watch screen's buttons as the screen draws it, in a scroll view, which gives it no more
// height than it asks for. The height is SwiftUI's own report of the layout, awaited: a button that is
// never laid out runs into the time limit.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)), .hostedViewsGone)
struct WatchButtonHeightTests {
    enum HomeButton: CaseIterable {
        case log
        case confirming
        case undo
        case anotherKind
        case legend

        @MainActor @ViewBuilder var view: some View {
            switch self {
            // As WatchHomeView draws it, whose button is its own.
            case .log: Button("Log") {}.buttonStyle(WatchLogButtonStyle(isConfirming: false))
            case .confirming: Button("Logged") {}.buttonStyle(WatchLogButtonStyle(isConfirming: true))
            case .undo: WatchUndoButton(kind: .migraine) {}
            case .anotherKind: WatchAnotherKindButton {}
            case .legend: WatchLegendButton {}
            }
        }
    }

    @Test(
        "No button on the watch gets less than 44 points of height, whatever the text size",
        arguments: HomeButton.allCases,
        [DynamicTypeSize.xSmall, .small, .medium, .large]
    )
    func noButtonGetsLessThan44Points(button: HomeButton, textSize: DynamicTypeSize) async throws {
        let (heights, laidOut) = AsyncStream<CGFloat>.makeStream()
        let sut = ScrollView {
            button.view.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { laidOut.yield($0) }
        }

        try await ViewHosting.host(sut.environment(\.dynamicTypeSize, textSize)) {
            let actual = try #require(await heights.first { @Sendable in $0 > 0 })

            #expect(actual >= 44)
        }
    }
}
#endif
