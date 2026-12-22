import Afluent
import DesignSystem
import HealthService
import os
import SwiftUI

/// The settings screen's offer to learn from the person's Health data: a heading, one line on what
/// is read and where, and a large button that asks, or that Health is in use once asked.
///
/// HealthKit's sheet asks about each kind of data on its own, and never tells the app which the
/// person allowed, so once they have answered the section says only that Headfront uses what they
/// share, and where to change it. On a device without Health data it says so. The app works the
/// same whatever they answer.
struct HealthSection: View {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "HealthSection")
    /// Where the person's answer stands, the settings' own.
    @Binding var step: HealthStep
    // The settings' own, resolved in their container: SwiftUI builds this section from their
    // `body`, outside any container.
    /// The service that asks for Health data.
    let healthService: HealthService
    // Given by SettingsView rather than read from the environment here: ViewInspector builds a child
    // view outside SwiftUI, where an @Environment property holds the host's value only when the
    // library's byte-pattern injection finds exactly one match in the struct's bytes; when it
    // doesn't, the property reads the simulator's.
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var rowHeight: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            Text("Your Health data")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("""
                Headfront can learn whether your sleep, heart, activity, cycle and mood come before your \
                pain. It reads them from the Health app on this \(deviceName) and keeps nothing.
                """)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            answer
        }
        // The work starts from the step, so the button is drawn as pressed before HealthKit's sheet
        // shows, and leaving the settings mid-question stops waiting for the answer.
        .task(id: step) {
            await work(from: step)
        }
    }

    /// Finds out whether the person was asked when `step` is checking, asks when they tapped, and
    /// shows where it stands.
    private func work(from step: HealthStep) async {
        switch step {
        case .checking:
            let access: HealthFeatureAccess
            do {
                access = try await healthService.featureAccess().execute()
            } catch is CancellationError {
                Self.logger.debug("Checking for Health was cancelled")
                return
            } catch {
                // HealthKit couldn't say: offer to ask, which shows nothing to a person asked before.
                Self.logger.notice("Checking for Health failed: \(String(describing: error), privacy: .public)")
                access = .notRequested
            }
            guard !Task.isCancelled else { return }
            self.step = HealthStep(access)
        case .asking:
            let next: HealthStep
            do {
                try await healthService.requestFeatureAuthorization().execute()
                next = .inUse
            } catch is CancellationError {
                Self.logger.debug("Asking for Health was cancelled")
                return
            } catch HealthServiceError.unavailable {
                next = .unavailable
            } catch {
                Self.logger.error("Asking for Health failed: \(String(describing: error), privacy: .public)")
                next = .failed
            }
            guard !Task.isCancelled else { return }
            self.step = next
        case .undecided, .inUse, .unavailable, .failed:
            return
        }
    }

    @ViewBuilder private var answer: some View {
        switch step {
        case .checking, .undecided, .asking:
            askButton
        case .failed:
            words("Health couldn't ask just now. Try again.")
            askButton
        case .inUse:
            words("Headfront uses the Health data you share. Health decides which kinds you share; change them in the Health app.")
        case .unavailable:
            words("This device keeps no Health data.")
        }
    }

    private var askButton: some View {
        Button { step = .asking } label: {
            Text("Use your Health data for predictions")
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: rowHeight)
        }
        .buttonStyle(.bordered)
        .tint(Color.textPrimary)
        // While the section finds out whether the person was asked, and once asked, until they
        // answer HealthKit's sheet.
        .disabled(step == .checking || step == .asking)
        .accessibilityLabel("Use your Health data for predictions")
        .accessibilityHint("Asks to read your sleep, heart, activity, cycle and mood from the Health app.")
        .accessibilityIdentifier("useHealth")
    }

    private func words(_ text: String) -> some View {
        Text(text)
            .font(.title2Regular)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("healthAnswer")
    }
}

/// Where the Health section stands: whether the person was asked, or that the question is up.
enum HealthStep: Hashable {
    /// The section is finding out whether the person was asked.
    case checking
    /// The person hasn't been asked: the section offers to ask.
    case undecided
    /// HealthKit's sheet is showing.
    case asking
    /// The person answered HealthKit's sheet; the app reads what they share.
    case inUse
    /// The device keeps no Health data.
    case unavailable
    /// HealthKit couldn't ask; the section offers to ask again.
    case failed

    /// Where the section stands once the access is `access`.
    init(_ access: HealthFeatureAccess) {
        switch access {
        case .unavailable: self = .unavailable
        case .notRequested: self = .undecided
        case .requested: self = .inUse
        }
    }
}
