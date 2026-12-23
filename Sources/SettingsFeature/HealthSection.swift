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
    @ScaledSpacing(.betweenItems) private var rowSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            SectionHeading("Your Health data")
            Text("""
                Headfront can learn whether your sleep, heart, activity, cycle and mood come before your \
                pain. It reads them from the Health app on this \(deviceName) and keeps nothing.
                """)
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .leadingReadableWidth()
            answer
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
        }
        .buttonStyle(.compact)
        .tint(Color.front)
        // While the section finds out whether the person was asked, and once asked, until they
        // answer HealthKit's sheet.
        .disabled(step == .checking || step == .asking)
        .accessibilityLabel("Use your Health data for predictions")
        .accessibilityHint("Asks to read your sleep, heart, activity, cycle and mood from the Health app.")
        .accessibilityIdentifier("useHealth")
    }

    private func words(_ text: String) -> some View {
        InlineNote(text)
            .leadingReadableWidth()
            .accessibilityIdentifier("healthAnswer")
    }
}

/// Where the Health section stands: whether the person was asked, or that the question is up.
enum HealthStep: Hashable {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "HealthStep")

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

    // SettingsView runs it from the step, on the whole screen rather than the page, so the list says
    // whether Health is in use, the button is drawn as pressed before HealthKit's sheet shows, and
    // leaving the settings mid-question stops waiting for the answer.
    /// Finds out whether the person was asked when checking, asks when they tapped, and returns where
    /// the section stands after; nil when there is nothing to do or the wait was cancelled.
    ///
    /// - Parameter healthService: The service that asks.
    /// - Returns: The step after this one, or nil.
    func outcome(healthService: HealthService) async -> HealthStep? {
        switch self {
        case .checking:
            let access: HealthFeatureAccess
            do {
                access = try await healthService.featureAccess().execute()
            } catch is CancellationError {
                Self.logger.debug("Checking for Health was cancelled")
                return nil
            } catch {
                // HealthKit couldn't say: offer to ask, which shows nothing to a person asked before.
                Self.logger.notice("Checking for Health failed: \(String(describing: error), privacy: .public)")
                access = .notRequested
            }
            guard !Task.isCancelled else { return nil }
            return HealthStep(access)
        case .asking:
            let next: HealthStep
            do {
                try await healthService.requestFeatureAuthorization().execute()
                next = .inUse
            } catch is CancellationError {
                Self.logger.debug("Asking for Health was cancelled")
                return nil
            } catch HealthServiceError.unavailable {
                next = .unavailable
            } catch {
                Self.logger.error("Asking for Health failed: \(String(describing: error), privacy: .public)")
                next = .failed
            }
            guard !Task.isCancelled else { return nil }
            return next
        case .undecided, .inUse, .unavailable, .failed:
            return nil
        }
    }

    /// Whether the app reads what the person shares from Health.
    var isInUse: Bool {
        self == .inUse
    }
}
