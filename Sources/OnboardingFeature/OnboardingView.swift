import Afluent
import BarometerService
import DependencyInjection
import LocationService
import Onboarding
import os
import SwiftUI
import SwiftUITracking
import Trackers
import UsageAnalytics

/// The onboarding, one page at a time: how often weather and falling air pressure set off
/// migraines, from the studies cited, what Headfront does, then motion access for the barometer and
/// the location, each explained and asked for, and last whether the person will share how they use
/// the app, off unless they turn it on.
///
/// On a device with no barometer, such as an iPad, there is no motion page and nothing asks for
/// motion access: the location page follows what Headfront does, and says the pressure comes from
/// the weather where the person is and the readings synced from their iPhone. The words name the
/// device by the environment's `deviceName` ("Shows the iPad's question…").
///
/// The pages that show figures offer the sources they come from, and every page offers Skip, even
/// while the system's question shows, which stops waiting for its answer. A permission page offers
/// to ask while the person hasn't been asked, and says what they chose once they have, so the
/// onboarding shown again (from Settings) asks nothing twice. "Not now", and a
/// refusal at the system's question, go on as allowing does: the app works without either.
///
/// Finishing it or skipping it is kept in the ``Onboarding/OnboardingRecord``, and tracked through
/// the environment's tracker as ``UsageAnalytics/OnboardingEnded``, which records it only once the
/// person opted in, then the view calls its `onFinish`.
public struct OnboardingView: View {
    private static let logger = Logger(subsystem: "OnboardingFeature", category: "OnboardingView")
    @ConstructorInjected(Container.barometerService) private var barometerService: BarometerService
    @ConstructorInjected(Container.locationService) private var locationService: LocationService
    @ConstructorInjected(Container.onboardingRecord) private var record: OnboardingRecord
    @ConstructorInjected(Container.analyticsClient) private var analytics: AnalyticsClient
    @Environment(\.tracker) private var tracker
    @Environment(\.deviceName) private var deviceName
    @State private var state = ViewState.weather
    private let onFinish: () -> Void
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The onboarding from its first page, resolving its services from the current container.
    ///
    /// - Parameter onFinish: Called once, on the main actor, when the person skips the onboarding or
    ///   finishes its last page, after the record keeps it.
    public init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    public var body: some View {
        content
            // Reading an answer and asking for one start from the state, so a page is drawn before
            // its work begins, and a page left mid-question stops waiting.
            .task(id: state) {
                await advance(from: state)
            }
            .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .weather:
            InformationPageView(
                page: .weather,
                onNext: { show(.pressure) },
                onSources: { show(.sources(returningTo: .weather)) },
                onSkip: skip
            )
        case .pressure:
            InformationPageView(
                page: .pressure,
                onNext: { show(.headfront) },
                onSources: { show(.sources(returningTo: .pressure)) },
                onSkip: skip
            )
        case .headfront:
            InformationPageView(
                page: .headfront,
                // A device without a barometer has nothing to ask motion access for, so it never
                // shows the motion prompt, and the page goes straight to the location.
                onNext: { show(barometerService.isAvailable ? .motion(.checking) : .location(.checking)) },
                onSources: nil,
                onSkip: skip
            )
        case .motion(let step):
            PermissionPageView(
                page: .motion(deviceName: deviceName),
                step: step,
                onAllow: { show(.motion(.asking)) },
                onContinue: { show(.location(.checking)) },
                onSkip: skip
            )
        case .location(let step):
            PermissionPageView(
                page: .location(deviceName: deviceName, hasBarometer: barometerService.isAvailable),
                step: step,
                onAllow: { show(.location(.asking)) },
                onContinue: { show(.analytics(granted: analytics.isGranted)) },
                onSkip: skip
            )
        case .analytics(let granted):
            AnalyticsPageView(
                granted: granted,
                onAllow: {
                    analytics.setGranted(true)
                    finish()
                },
                onContinue: finish,
                onSkip: skip,
                deviceName: deviceName
            )
        case .sources(let page):
            SourcesView { show(page) }
        case .finished:
            // Whoever showed the onboarding takes it away in the same update.
            EmptyView()
        }
    }

    private func advance(from state: ViewState) async {
        switch state {
        case .motion(.checking):
            show(.motion(PermissionStep(barometerService.authorizationStatus)))
        case .location(.checking):
            let status = await locationService.authorizationStatus
            show(.location(PermissionStep(status)))
        case .motion(.asking):
            await ask(barometerService.requestAuthorization())
            show(.location(.checking))
        case .location(.asking):
            await ask(locationService.requestWhenInUseAuthorization())
            show(.analytics(granted: analytics.isGranted))
        case .weather, .pressure, .headfront, .motion, .location, .analytics, .sources, .finished:
            break
        }
    }

    // Whatever the answer, or a failure, the onboarding goes on: the app works without either
    // permission, so the answer itself isn't needed here.
    private func ask<Answer>(_ request: any AsynchronousUnitOfWork<Answer>) async {
        do {
            _ = try await request.execute()
        } catch is CancellationError {
            // The request throws this once cancelled, which means the page went away; the caller's
            // next step then does nothing.
        } catch {
            // A device with no barometer ends up here; the app goes on without it.
            Self.logger.notice("Asking for a permission failed: \(String(describing: error), privacy: .public)")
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
    // it shows), so no answer arriving later moves the onboarding on or finishes it twice.
    private func end(_ outcome: OnboardingEnded.Outcome) {
        guard !Task.isCancelled, state != .finished else { return }
        state = .finished
        record.markFinished()
        tracker.track(OnboardingEnded(outcome: outcome))
        onFinish()
    }
}

extension OnboardingView {
    /// What the onboarding shows: a case for each page, and the sources screen.
    private indirect enum ViewState: Hashable {
        /// Weather as a common trigger.
        case weather
        /// Falling pressure, and how it differs from person to person.
        case pressure
        /// What Headfront does, and that it isn't medical advice.
        case headfront
        /// Motion access for the barometer, at `step`, on a device that has one.
        case motion(PermissionStep)
        /// The location, at `step`.
        case location(PermissionStep)
        /// Whether the person will share how they use the app, which they did on an earlier
        /// showing when `granted`.
        case analytics(granted: Bool)
        /// The studies cited, with Back returning to `returningTo`.
        case sources(returningTo: ViewState)
        /// The person finished or skipped the onboarding.
        case finished
    }
}
