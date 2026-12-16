import DependencyInjection
import HistoryFeature
import HomeFeature
import LocationPermissionFeature
import LocationService
import SettingsFeature
import SwiftUI

/// The app's first view: the screen that asks for the location while the person hasn't been asked,
/// then the home, history and settings screens, under a bar of three large buttons that goes
/// between them.
///
/// A person who has already answered, either way, goes straight to the home screen. One who
/// hasn't sees the location permission screen first, and the home screen once they choose, whether
/// they allow it or tap "Not now".
///
/// The bar is one level deep: each button shows its screen in place of the one showing, which
/// stops, and the screen it shows starts afresh, so the home screen reads the pressure unit again
/// after a change in Settings.
public struct RootView: View {
    @ConstructorInjected(Container.locationService) private var locationService: LocationService
    // SwiftUI builds the screens below from `body`, outside any container, so they resolve their
    // services in the one this view was made in.
    private let container = Container.current
    @State private var state = ViewState.starting
    // Which of the three the bar shows: an input to the `.home` state rather than a state of its
    // own, so the bar remembers it while the view lasts.
    @State private var screen = Screen.home
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The view, resolving the location service, and the screens it shows their services, from the
    /// current container.
    public init() { }

    public var body: some View {
        // One container for every state, so the task runs once, when the view first appears.
        ZStack {
            content
        }
        .task {
            await showFirstScreen()
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .starting:
            // The authorization is read on the main actor in a moment; nothing to show meanwhile.
            Color.clear
        case .askingForLocation:
            withContainer(container) {
                LocationPermissionView { show(.home) }
            }
        case .home:
            VStack(spacing: 0) {
                selectedScreen
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                TabBar(selection: $screen)
            }
        }
    }

    @ViewBuilder private var selectedScreen: some View {
        switch screen {
        case .home:
            withContainer(container) {
                HomeView()
            }
        case .history:
            withContainer(container) {
                HistoryView()
            }
        case .settings:
            withContainer(container) {
                SettingsView()
            }
        }
    }

    private func showFirstScreen() async {
        guard state == .starting else { return }
        let status = await locationService.authorizationStatus
        show(status == .notDetermined ? .askingForLocation : .home)
    }

    private func show(_ newState: ViewState) {
        guard !Task.isCancelled else { return }
        state = newState
    }
}

extension RootView {
    /// What the view shows: a case for each state it can be in.
    private enum ViewState: Equatable {
        /// Nothing yet, while it reads whether the person has been asked for the location.
        case starting
        /// The location permission screen, for a person who hasn't been asked.
        case askingForLocation
        /// The home, history and settings screens, one at a time, under the bar.
        case home
    }
}
