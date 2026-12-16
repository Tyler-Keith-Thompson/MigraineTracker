import Afluent
import DependencyInjection
import DesignSystem
import LocationService
import os
import SwiftUI

/// The screen that explains, in large plain words, why the app would like the person's location,
/// and asks for it only if they choose to allow it.
///
/// "Allow location" asks the location service, which shows the system's prompt, and finishes once
/// the person has answered. "Not now" finishes at once without asking. Either way the app goes on,
/// with or without a location.
public struct LocationPermissionView: View {
    private static let logger = Logger(subsystem: "LocationPermissionFeature", category: "LocationPermissionView")
    @ConstructorInjected(Container.locationService) private var locationService: LocationService
    @State private var state = ViewState.explaining
    private let onFinish: () -> Void
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving its location service from the current container.
    ///
    /// - Parameter onFinish: Called once, on the main actor, when the person has chosen: after
    ///   they answer the system's prompt, or as soon as they tap "Not now".
    public init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Image(systemName: "location.circle.fill")
                    .font(.largeTitleBold)
                    .imageScale(.large)
                    .foregroundStyle(Color.actionPrimary)
                    .accessibilityHidden(true)

                Text("Can the app use your location?")
                    .font(.largeTitleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                Text("""
                    It notes roughly where you are each time it reads the air pressure, so your pressure \
                    history matches the places you've been. It keeps only a rough area, never your exact spot.
                    """)
                    .font(.title2Regular)
                    .foregroundStyle(Color.textPrimary)

                Text("""
                    Later, it will also use your location to get the weather data for your area and to show \
                    the pressure around you on a map.
                    """)
                    .font(.title2Regular)
                    .foregroundStyle(Color.textPrimary)

                Text("""
                    You can say no. The app still reads the pressure from your iPhone, and you can turn \
                    location on later in Settings.
                    """)
                    .font(.title2Regular)
                    .foregroundStyle(Color.textPrimary)

                VStack(spacing: 16) {
                    Button {
                        state = .asking
                    } label: {
                        Text("Allow location")
                            .font(.title2Bold)
                            .frame(maxWidth: .infinity)
                    }
                    // The prominent style draws its label in white, which the text color must not
                    // override.
                    .buttonStyle(.borderedProminent)
                    .tint(Color.actionPrimary)
                    .accessibilityLabel("Allow location")
                    .accessibilityHint("Shows the iPhone's question about sharing your location.")

                    Button {
                        onFinish()
                    } label: {
                        Text("Not now")
                            .font(.title2Bold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.textPrimary)
                    .accessibilityLabel("Not now")
                    .accessibilityHint("Goes on without your location.")
                }
                .controlSize(.extraLarge)
                .disabled(state == .asking)
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .task(id: state) {
            await askIfAllowed(state)
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    private func askIfAllowed(_ state: ViewState) async {
        guard state == .asking else { return }
        do {
            _ = try await locationService.requestWhenInUseAuthorization().execute()
        } catch is CancellationError {
            // The request throws this once cancelled, which means the screen went away; the check
            // below then skips onFinish.
        } catch {
            // Anything else is unexpected; the app goes on without the answer.
            Self.logger.error("Asking for the location failed: \(error.localizedDescription, privacy: .public)")
        }
        guard !Task.isCancelled else { return }
        onFinish()
    }
}

extension LocationPermissionView {
    /// What the screen shows: a case for each state it can be in.
    private enum ViewState: Equatable {
        /// The explanation, with both buttons ready.
        case explaining
        /// The explanation, its buttons disabled, while the system asks the person.
        case asking
    }
}
