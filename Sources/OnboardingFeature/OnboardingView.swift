import Announcements
import BarometerService
import DependencyInjection
import MigraineLog
import Onboarding
import SwiftUI
import SwiftUITracking
import Trackers
import UsageAnalytics

/// The onboarding, one page at a time: how often weather and falling air pressure set off
/// migraines, from the studies cited, what Headfront does, then motion access for the barometer and
/// the location, each explained and asked for; whether the person will share how they use the app,
/// crash reports and error logs included, off unless they turn it on; then notifications for the
/// question when a risk turns high, the Health data and the medications the predictions learn from,
/// the calendar, sync with their other devices, which is on unless they turn it off, and last the
/// kind of pain the one-tap button logs. Each page is an ``Onboarding/OnboardingPage``.
///
/// On a device with no barometer, such as an iPad, there is no motion page and nothing asks for
/// motion access: the location page follows what Headfront does, and says the pressure comes from
/// the weather where the person is and the readings synced from their iPhone. The words name the
/// device by the environment's `deviceName` ("Shows the iPad's question…").
///
/// Shown ``OnboardingShowing/everyPage``, it goes through every page, and a permission page whose
/// question the person has answered says what they chose, so it asks nothing twice. Shown
/// ``OnboardingShowing/unseenPages``, it first finds the pages the ``Onboarding/OnboardingRecord``
/// holds as unseen whose decision the person hasn't already made elsewhere (a permission granted
/// or refused, sync turned off, a main kind picked in Settings), and goes through only those, in
/// order; the others count as seen.
///
/// The pages that show figures offer the sources they come from, and every page offers Skip, even
/// while the system's question shows, which stops waiting for its answer. "Not now", and a refusal
/// at the system's question, go on as allowing does: the app works without any of them.
///
/// Finishing it or skipping it keeps every page of this showing as seen in the record, and is
/// tracked through the environment's tracker as ``UsageAnalytics/OnboardingEnded`` with how many
/// pages it held, which the tracker records only once the person opted in; then the view calls its
/// `onFinish`. A showing of the unseen pages that finds none to show keeps them seen and calls
/// `onFinish` without tracking.
public struct OnboardingView: View {
    @ConstructorInjected(Container.barometerService) private var barometerService: BarometerService
    @ConstructorInjected(Container.onboardingRecord) private var record: OnboardingRecord
    @ConstructorInjected(Container.analyticsClient) private var analytics: AnalyticsClient
    @ConstructorInjected(Container.mainPainKindPreference) private var kindPreference: MainPainKindPreference
    @ConstructorInjected(Container.announcementService) private var announcements: AnnouncementService
    @Environment(\.tracker) private var tracker
    @Environment(\.deviceName) private var deviceName
    @State private var state: ViewState
    /// The pages this showing goes through, in order.
    @State private var pages: [OnboardingPage]
    /// The pages kept as seen once this showing ends: the ones it goes through, and the ones it
    /// passed over as decided elsewhere.
    @State private var covered: Set<OnboardingPage>
    private let decisions = PageDecisions()
    private let onFinish: () -> Void
    /// Whether the showing began on an explanation, so the pages after it still need checking for
    /// a decision made elsewhere.
    private let passesOverDecidedPages: Bool
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The onboarding, resolving its services from the current container.
    ///
    /// - Parameters:
    ///   - showing: Which pages it shows: every one, from Settings, or those the person hasn't seen,
    ///     at launch.
    ///   - onFinish: Called once, on the main actor, when the person skips the onboarding or
    ///     finishes its last page, or when there is no page to show, after the record keeps them.
    public init(showing: OnboardingShowing, onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
        // Through the macro's stored resolver, since `record` is a computed property of self, which
        // can't be read until every stored property has a value.
        let unseen = showing == .everyPage ? OnboardingPage.allCases : _record.wrappedValue.unseenPages
        if let first = unseen.first, let explanation = ViewState(explaining: first) {
            // An explanation is never decided elsewhere, so it shows at once, and the pages after it
            // are checked while the person reads, unless every page shows.
            _pages = State(initialValue: unseen)
            _covered = State(initialValue: Set(unseen))
            _state = State(initialValue: explanation)
            passesOverDecidedPages = showing == .unseenPages
        } else {
            _pages = State(initialValue: [])
            _covered = State(initialValue: [])
            _state = State(initialValue: .preparing)
            passesOverDecidedPages = false
        }
    }

    public var body: some View {
        content
            // Reading an answer and asking for one start from the state, so a page is drawn before
            // its work begins, and a page left mid-question stops waiting.
            .task(id: state) {
                await advance(from: state)
            }
            .task {
                guard passesOverDecidedPages else { return }
                let shown = await decisions.undecided(pages)
                guard !Task.isCancelled else { return }
                pages = shown
            }
            .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .preparing, .finished:
            // The surface alone, for the moment the pages are found, and as whoever showed the
            // onboarding takes it away.
            Color.surface
                .ignoresSafeArea()
        case .weather:
            InformationPageView(
                page: .weather,
                onNext: { showPage(after: .weather) },
                onSources: { show(.sources(returningTo: .weather)) },
                onSkip: skip
            )
        case .pressure:
            InformationPageView(
                page: .pressure,
                onNext: { showPage(after: .pressure) },
                onSources: { show(.sources(returningTo: .pressure)) },
                onSkip: skip
            )
        case .headfront:
            InformationPageView(page: .headfront, onNext: { showPage(after: .headfront) }, onSources: nil, onSkip: skip)
        case .permission(let page, let step):
            permissionPage(page, step: step)
        case .sharing(let granted):
            AnalyticsPageView(
                granted: granted,
                onAllow: {
                    analytics.setGranted(true)
                    showPage(after: .sharing)
                },
                onContinue: { showPage(after: .sharing) },
                onSkip: skip,
                deviceName: deviceName
            )
        case .mainKind(let kind):
            MainKindPageView(
                kind: kind,
                onPick: { picked in
                    kindPreference.setKind(picked)
                    showPage(after: .mainKind)
                },
                onNotNow: { showPage(after: .mainKind) },
                onSkip: skip
            )
        case .sources(let page):
            SourcesView { show(page) }
        }
    }

    /// The permission page of `page` at `step`. Allow asks and "Not now" goes on, but for sync,
    /// which is already on: keeping it goes on, and "Not now" turns it off.
    private func permissionPage(_ page: OnboardingPage, step: PermissionStep) -> some View {
        PermissionPageView(
            page: copy(of: page),
            step: step,
            onAllow: { page == .sync ? showPage(after: page) : show(.permission(page, .asking)) },
            onContinue: { showPage(after: page) },
            onNotNow: { page == .sync ? show(.permission(page, .asking)) : showPage(after: page) },
            onSkip: skip
        )
    }

    /// The words of a permission page.
    private func copy(of page: OnboardingPage) -> PermissionPage {
        switch page {
        case .motion: .motion(deviceName: deviceName)
        case .location: .location(deviceName: deviceName, hasBarometer: barometerService.isAvailable)
        case .notifications: .notifications(deviceName: deviceName)
        case .health: .health(deviceName: deviceName)
        case .medications: .medications
        case .calendar: .calendar(deviceName: deviceName)
        default: .sync(deviceName: deviceName)
        }
    }

    private func advance(from state: ViewState) async {
        switch state {
        case .preparing:
            await prepare()
        case .permission(let page, .checking):
            guard let step = await decisions.step(of: page) else { return }
            show(.permission(page, step))
        case .permission(let page, .asking):
            switch await decisions.ask(page) {
            case .goesOn:
                showPage(after: page)
            case .syncTurnedOff:
                // Only once it is off, so a try that failed isn't counted as a switch.
                tracker.track(SyncSwitched(enabled: false))
                showPage(after: page)
            case .syncStillOn:
                guard !Task.isCancelled else { return }
                show(.permission(page, .notTurnedOff))
                announcements.announce(OnboardingCopy.syncStillOn)
            }
        default:
            break
        }
    }

    /// Finds the unseen pages whose decision the person hasn't made elsewhere, and shows the first,
    /// or ends with none shown.
    private func prepare() async {
        let unseen = record.unseenPages
        let shown = await decisions.undecided(unseen)
        guard !Task.isCancelled else { return }
        pages = shown
        covered = Set(unseen)
        guard let first = shown.first else {
            state = .finished
            record.markSeen(covered)
            onFinish()
            return
        }
        state = entry(of: first)
    }

    /// Shows the page after `page` in this showing, or finishes after the last.
    private func showPage(after page: OnboardingPage) {
        let next = pages.firstIndex(of: page).flatMap { index in pages.dropFirst(index + 1).first { applies($0) } }
        guard let next else {
            finish()
            return
        }
        show(entry(of: next))
    }

    // Read as the page comes up rather than as the view is made: whether the device has a barometer
    // matters only once the motion page would show.
    /// Whether `page` shows on this device: a device without a barometer has nothing to ask motion
    /// access for, so it never shows that page.
    private func applies(_ page: OnboardingPage) -> Bool {
        page != .motion || barometerService.isAvailable
    }

    /// Where `page` starts.
    private func entry(of page: OnboardingPage) -> ViewState {
        if let explanation = ViewState(explaining: page) {
            return explanation
        }
        switch page {
        case .sharing: return .sharing(granted: analytics.isGranted)
        case .mainKind: return .mainKind(kindPreference.kind)
        default: return .permission(page, .checking)
        }
    }

    private func show(_ newState: ViewState) {
        guard !Task.isCancelled else { return }
        state = newState
    }

    private func finish() {
        end(.finished)
    }

    private func skip() {
        end(.skipped)
    }

    // Leaving the page's state also cancels a question still waiting for its answer (Skip while
    // it shows), so no answer arriving later moves the onboarding on or finishes it twice. Skip
    // keeps every page of the showing seen, the ones not reached too.
    private func end(_ outcome: OnboardingEnded.Outcome) {
        guard !Task.isCancelled, state != .finished else { return }
        state = .finished
        record.markSeen(covered)
        tracker.track(OnboardingEnded(outcome: outcome, pageCount: pages.filter(applies).count))
        onFinish()
    }
}
