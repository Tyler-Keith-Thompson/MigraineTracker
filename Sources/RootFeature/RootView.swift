import DependencyInjection
import DesignSystem
import HistoryFeature
import HomeFeature
import InsightsFeature
import Onboarding
import OnboardingFeature
import OptionalFeatures
import SettingsFeature
import SwiftUI
import SwiftUITracking
import UsageAnalytics

/// The app's first view: the onboarding's pages the person hasn't seen, then the home, history,
/// insights and settings screens, under a bar of four large buttons that goes between them.
///
/// A person who has seen every page of the onboarding, on this launch or an earlier one, goes
/// straight to the home screen. One who hasn't sees the pages they haven't, the whole onboarding the
/// first time, and the home screen once they finish or skip them, whatever they answered to its
/// questions.
///
/// The bar is one level deep: each button shows its screen in place of the one showing, which
/// stops, and the screen it shows starts afresh, so the home screen reads the pressure unit again
/// after a change in Settings, and the history screen shows the optional features turned on there.
///
/// An entry whose save, or whose removal by Undo or in the log, failed after the person left the screen
/// they asked for it on shows in a card over whichever screen they are on, above it and never over its
/// buttons or the bar: that it wasn't saved, or wasn't removed, when it started, "Try again" and a
/// dismissal, one for each entry lost. Once saved or removed, the card says so until
/// the person does something else in it or goes to another screen. At the accessibility text sizes the
/// card shows in the screen's place, over the bar's screen but not the bar; the screen under it goes on
/// as it was, hidden from VoiceOver, and is back once every entry is dismissed, or saved or removed and put away.
///
/// Every screen under it names the device by its kind, "iPhone" or "iPad", through the
/// environment's `deviceName`, which the app sets around it from the device's idiom.
///
/// Each screen, and the onboarding, is tracked as viewed through the environment's tracker each time
/// it appears, by its ``UsageAnalytics/ScreenName``, which the tracker records only once the person
/// opted in to usage analytics.
public struct RootView: View {
    @ConstructorInjected(Container.onboardingRecord) private var onboardingRecord: OnboardingRecord
    @ConstructorInjected(Container.optionalFeaturePreference) private var featurePreference: OptionalFeaturePreference
    private let lostMigraines = LostMigrainesServices()
    // SwiftUI builds the screens below from `body`, outside any container, so they resolve their
    // services in the one this view was made in.
    private let container = Container.current
    @State private var state: ViewState
    // Which of the four the bar shows: an input to the `.home` state rather than a state of its
    // own, so the bar remembers it while the view lasts.
    @State private var screen = Screen.home
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The view, resolving the onboarding record, the optional features turned on, and the screens it shows their services, from the
    /// current container.
    public init() {
        // Through the macro's stored resolver, since `onboardingRecord` is a computed property of
        // self, which can't be read until every stored property, `_state` included, has a value.
        _state = State(initialValue: _onboardingRecord.wrappedValue.unseenPages.isEmpty ? .home : .onboarding)
    }

    public var body: some View {
        // One container for every state, so the inspection hook stays attached as the state changes.
        ZStack {
            content
        }
        // The surface behind every screen, and the front blue for every system control under it.
        .background(Color.surface)
        .tint(Color.front)
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .onboarding:
            withContainer(container) {
                OnboardingView(showing: .unseenPages) { state = .home }
                    .trackScreen(ScreenName.onboarding.rawValue)
            }
        case .home:
            // Above the screen rather than over it, so it hides none of its words or buttons. The layout
            // changes rather than the view, so a screen showing as an entry is lost goes on as it was.
            let layout = lostMigraines.lost.entries.isEmpty ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(CardOverScreen())
            layout {
                LostMigrainesPanel(services: lostMigraines, dates: dates, isCoveringScreen: isScreenCovered)
                // Over the screen rather than instead of it, so what the person was doing there is kept;
                // the cover's surface takes every touch.
                selectedScreen
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(isScreenCovered)
                    .overlay {
                        if isScreenCovered {
                            LostMigrainesCover(services: lostMigraines, dates: dates)
                        }
                    }
                TabBar(selection: $screen)
            }
            .onChange(of: screen) { lostMigraines.lost.putAwayDone() }
        }
    }

    // For an entry saved or removed too: over the screen, a card that says so has no room to be read at these sizes.
    /// Whether the card of the entries lost shows in the screen's place.
    private var isScreenCovered: Bool {
        dynamicTypeSize.isAccessibilitySize && !lostMigraines.lost.entries.isEmpty
    }

    /// How the card writes when an entry started.
    private var dates: LostMigraineDates {
        LostMigraineDates(locale: locale, calendar: calendar, timeZone: timeZone, clock: lostMigraines.clock)
    }

    @ViewBuilder private var selectedScreen: some View {
        switch screen {
        case .home:
            withContainer(container) {
                HomeView(optionalFeatures: featurePreference.turnedOn)
                    .trackScreen(ScreenName.home.rawValue)
            }
        case .history:
            withContainer(container) {
                // Read each time the bar shows the screen, so a feature turned on in Settings is there.
                HistoryView(optionalFeatures: featurePreference.turnedOn)
                    .trackScreen(ScreenName.history.rawValue)
            }
        case .insights:
            withContainer(container) {
                InsightsView()
                    .trackScreen(ScreenName.insights.rawValue)
            }
        case .settings:
            withContainer(container) {
                SettingsView()
                    .trackScreen(ScreenName.settings.rawValue)
            }
        }
    }
}

extension RootView {
    /// What the view shows: a case for each state it can be in.
    private enum ViewState: Equatable {
        /// The onboarding's pages the person hasn't seen.
        case onboarding
        /// The home, history, insights and settings screens, one at a time, under the bar.
        case home
    }
}
