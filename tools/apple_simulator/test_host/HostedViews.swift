#if os(watchOS)
    import Combine
    import SwiftUI
    import WatchKit

    /// The views ViewInspector hosts in the watchOS host app, one above another, each as long as its
    /// test hosts it.
    ///
    /// A test that opens a sheet posts `awaitHostedViewsGone` when it ends, and waits for
    /// `hostedViewsGone`, posted once no hosted view and no sheet one opened is left.
    struct HostedViews: View {
        let subject: CurrentValueSubject<[(String, AnyView)], Never>
        @State private var views: [(String, AnyView)] = []

        var body: some View {
            ZStack {
                ForEach(views, id: \.0) { HostedView(content: $0.1) }
            }
            // A sheet that finishes opening once its view has gone is never closed by anyone. With no view
            // hosted, whatever covers the screen is one.
            .onDisappear {
                guard subject.value.isEmpty else { return }
                WKApplication.shared().rootInterfaceController?.dismiss()
            }
            .onReceive(subject) { views = $0 }
            .onReceive(NotificationCenter.default.publisher(for: .awaitHostedViewsGone)) { _ in
                HostedLifetime.postIfNoneIsLeft()
            }
        }
    }

    /// A hosted view, which shares its lifetime with the sheets it opens.
    private struct HostedView: View {
        let content: AnyView
        @State private var lifetime: HostedLifetime?

        var body: some View {
            content
                // A sheet keeps the environment of the view that opened it until it has left the screen.
                .environment(\.hostedLifetime, lifetime)
                // Made here, as a view's initial state is made again each time its parent draws.
                .onAppear { lifetime = lifetime ?? HostedLifetime() }
        }
    }

    /// An object that lives as long as a hosted view or a sheet it opened.
    @MainActor
    private final class HostedLifetime {
        private static var count = 0

        init() {
            Self.count += 1
        }

        isolated deinit {
            Self.count -= 1
            Self.postIfNoneIsLeft()
        }

        /// Says that every hosted view has gone, unless one is left.
        static func postIfNoneIsLeft() {
            guard count == 0 else { return }
            NotificationCenter.default.post(name: .hostedViewsGone, object: nil)
        }
    }

    extension EnvironmentValues {
        @Entry fileprivate var hostedLifetime: HostedLifetime?
    }

    extension Notification.Name {
        fileprivate static let awaitHostedViewsGone = Self("awaitHostedViewsGone")
        fileprivate static let hostedViewsGone = Self("hostedViewsGone")
    }
#endif
