import Afluent
import DesignSystem
import HealthService
import os
import SwiftUI
import UsageAnalytics

/// The settings screen's offer to learn from the person's Health data: a heading, one line on what
/// is read and where, and a large button that asks, or that Health is in use once asked.
///
/// HealthKit's sheet asks about each kind of data on its own, and never tells the app which the
/// person allowed, so once they have answered the section says only that Headfront uses what they
/// share, and where to change it, under a switch of the app's own, on until they turn it off, and
/// where to remove the app's access for good in the Health app, as iOS gives an app no way to give it
/// up. On a device without Health data it says so. What asking ended in, or a switch turned back on that
/// didn't stay, VoiceOver says in the same words. The app works the same whatever they answer.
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
    /// The app's own switch for the Health data, which shows once the person answered HealthKit's
    /// sheet.
    let use: DataUseSwitch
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
            words
            askButton
        case .inUse, .confirming:
            DataUseControls(source: .health, use: use) {
                words
            }
        case .unavailable:
            words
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

    @ViewBuilder private var words: some View {
        if let words = step.words(isOn: use.isOn) {
            InlineNote(words)
                .leadingReadableWidth()
                .accessibilityIdentifier("healthAnswer")
        }
    }
}

/// Where the Health section stands: whether the person was asked, or that the question is up.
enum HealthStep: SettingsStep {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "HealthStep")

    /// The section is finding out whether the person was asked.
    case checking
    /// The person hasn't been asked: the section offers to ask.
    case undecided
    /// HealthKit's sheet is showing.
    case asking
    /// The person answered HealthKit's sheet; the app reads what they share while its switch is on.
    case inUse
    // Apart from checking, which offers to ask meanwhile: the switch stays where the person's finger
    // is, and VoiceOver's focus with it, while HealthKit says whether they were asked.
    /// The person turned the switch back on: the section finds out whether they were asked, showing
    /// the switch meanwhile, and offers to ask only when they weren't.
    case confirming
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
        case .checking, .confirming:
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

    // A switch turned back on that stays in use says so itself, with its own value.
    /// Whether the person was asked, or the switch they turned back on goes away.
    func announces(_ next: HealthStep) -> Bool {
        switch self {
        case .asking: true
        case .confirming: !next.isInUse
        case .checking, .undecided, .inUse, .unavailable, .failed: false
        }
    }

    /// What the section says of where it stands, or nil while it only offers to ask or asks.
    ///
    /// - Parameter isOn: Whether the app's own switch for the Health data is on.
    func words(isOn: Bool) -> String? {
        switch self {
        case .checking, .undecided, .asking: nil
        case .inUse, .confirming:
            isOn
                ? "Headfront uses the Health data you share. Health decides which kinds you share; change them in the Health app."
                : "Off. Headfront reads none of your Health data for its predictions."
        case .unavailable: "This device keeps no Health data."
        case .failed: "Health couldn't ask just now. Try again."
        }
    }

    /// Whether the person answered HealthKit's sheet, so the app reads what they share while its
    /// switch is on.
    var isInUse: Bool {
        self == .inUse || self == .confirming
    }
}
