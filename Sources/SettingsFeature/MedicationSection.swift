import Afluent
import DesignSystem
import HealthService
import os
import SwiftUI
import UsageAnalytics

// Beside the Health section rather than in it: HealthKit asks about medications in a sheet of its
// own, one by one, and shows it each time, so the person can change which they share; the Health
// section's sheet shows once. Rejected: one button for both (two sheets in a row, and no way back to
// the medications' alone).
/// The settings screen's offer to learn from the medication doses the person logs in Health: a
/// heading, one line on what is read, and a large button that shows HealthKit's sheet, where the
/// person picks which medications to share.
///
/// Once the person shares some, the section shows a switch of the app's own, on until they turn it
/// off, says how many and the button changes which, and says where to remove the app's access for
/// good in the Health app, as iOS gives an app no way to give it up. On a device without Health data
/// it says so; that none is shared, only once the person's tap ended so. What asking ended in, or a
/// switch turned back on that didn't stay, VoiceOver says in the same words. The app only reads doses
/// and never writes one, and works the same whatever the person picks.
struct MedicationSection: View {
    /// Where the person's answer stands, the settings' own.
    @Binding var step: MedicationStep
    // The settings' own, resolved in their container: SwiftUI builds this section from their
    // `body`, outside any container.
    /// The service that asks for the medications.
    let healthService: HealthService
    /// The app's own switch for the medications, which shows once the person shares some.
    let use: DataUseSwitch
    @ScaledSpacing(.betweenItems) private var rowSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            SectionHeading("Your medications")
            Text("""
                Headfront can learn whether the doses you log in the Health app come before your pain. \
                You pick which medications it reads, and it keeps nothing.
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
        case .checking, .noneShared, .asking, .answered:
            askButton("Use your medications for predictions", identifier: "useMedications")
        case .shared, .confirming:
            DataUseControls(source: .medications, use: use) {
                words
                if use.isOn {
                    askButton("Change which medications", identifier: "changeMedications")
                }
            }
        case .noneSharedAfterTap, .failed:
            words
            askButton("Use your medications for predictions", identifier: "useMedications")
        case .unavailable:
            words
        }
    }

    private func askButton(_ title: String, identifier: String) -> some View {
        Button { step = .asking } label: {
            Text(title)
        }
        .buttonStyle(.compact)
        .tint(Color.front)
        // While the section finds out what the person shares, and once asked, until they answer
        // HealthKit's sheet.
        .disabled(step == .checking || step == .asking || step == .answered)
        .accessibilityLabel(title)
        .accessibilityHint("Shows the Health app's list of your medications to pick from.")
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var words: some View {
        if let words = step.words(isOn: use.isOn) {
            InlineNote(words)
                .leadingReadableWidth()
                .accessibilityIdentifier("medicationsAnswer")
        }
    }
}

/// Where the medication section stands: what the person shares, or that the question is up.
enum MedicationStep: SettingsStep {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "MedicationStep")

    /// The section is finding out which medications the person shares.
    case checking
    /// The person shares none, or wasn't asked: the section offers to ask.
    case noneShared
    // Apart from noneShared, which the page opens on and says nothing of: here the person did something
    // and is told what it came to.
    /// The person shares none, as they left HealthKit's sheet or turned the switch back on: the section
    /// says so, until they leave the page, and offers to ask.
    case noneSharedAfterTap
    /// The person shares `count` medications: the section offers to change which, and the app reads
    /// their doses while its switch is on.
    case shared(count: Int)
    // Apart from checking, which offers to ask meanwhile: the switch stays where the person's finger
    // is, and VoiceOver's focus with it, while HealthKit says what they share.
    /// The person turned the switch back on, having shared `count` medications: the section finds
    /// out what they share now, showing the switch meanwhile.
    case confirming(count: Int)
    /// HealthKit's sheet is showing.
    case asking
    // Apart from checking, which the page starts as it opens: what this one ends in answers the
    // person's tap.
    /// The person answered HealthKit's sheet: the section finds out what they share now.
    case answered
    /// The device keeps no Health data.
    case unavailable
    /// HealthKit couldn't ask; the section offers to ask again.
    case failed

    /// Where the section stands once the access is `access`.
    init(_ access: MedicationAccess) {
        switch access {
        case .unavailable: self = .unavailable
        case .noneShared: self = .noneShared
        case .shared(let count): self = .shared(count: count)
        }
    }

    // SettingsView runs it from the step, on the whole screen rather than the page, so the list says
    // whether medications are read, the button is drawn as pressed before HealthKit's sheet shows,
    // and leaving the settings mid-question stops waiting for the answer.
    /// Finds out which medications the person shares when checking or once they answered, asks when
    /// they tapped, and returns where the section stands after; nil when there is nothing to do or the
    /// wait was cancelled.
    ///
    /// - Parameter healthService: The service that asks.
    /// - Returns: The step after this one, or nil.
    func outcome(healthService: HealthService) async -> MedicationStep? {
        switch self {
        case .checking, .confirming, .answered:
            let access: MedicationAccess?
            do {
                access = try await healthService.medicationAccess().execute()
            } catch is CancellationError {
                Self.logger.debug("Checking the medications was cancelled")
                return nil
            } catch {
                // HealthKit couldn't say: offer to ask, which shows the person what they share.
                Self.logger.notice("Checking the medications failed: \(String(describing: error), privacy: .public)")
                access = nil
            }
            guard !Task.isCancelled else { return nil }
            return step(reading: access)
        case .asking:
            let next: MedicationStep
            do {
                try await healthService.requestMedicationAuthorization().execute()
                // HealthKit doesn't say what the person picked; the next step reads it.
                next = .answered
            } catch is CancellationError {
                Self.logger.debug("Asking for the medications was cancelled")
                return nil
            } catch HealthServiceError.unavailable {
                next = .unavailable
            } catch {
                Self.logger.error("Asking for the medications failed: \(String(describing: error), privacy: .public)")
                next = .failed
            }
            guard !Task.isCancelled else { return nil }
            return next
        case .noneShared, .noneSharedAfterTap, .shared, .unavailable, .failed:
            return nil
        }
    }

    /// Where the section stands once it read `access`, nil when HealthKit couldn't say: that none is
    /// shared is said only when read, and only to a person whose tap led here.
    private func step(reading access: MedicationAccess?) -> MedicationStep {
        guard let access else { return .noneShared }
        return access == .noneShared && self != .checking ? .noneSharedAfterTap : MedicationStep(access)
    }

    // A switch turned back on that stays in use says so itself, with its own value.
    /// Whether the person was asked, or picked in HealthKit's sheet, or the switch they turned back on
    /// goes away.
    func announces(_ next: MedicationStep) -> Bool {
        switch self {
        case .asking, .answered: true
        case .confirming: !next.isInUse
        case .checking, .noneShared, .noneSharedAfterTap, .shared, .unavailable, .failed: false
        }
    }

    /// What the section says of where it stands, or nil while it only offers to ask, asks or finds out.
    ///
    /// - Parameter isOn: Whether the app's own switch for the medications is on.
    func words(isOn: Bool) -> String? {
        switch self {
        case .checking, .noneShared, .asking, .answered: nil
        case .noneSharedAfterTap: "No medications shared."
        case .shared(let count), .confirming(let count):
            isOn
                ? "Headfront reads the doses of \(count) \(count == 1 ? "medication" : "medications") you share."
                : "Off. Headfront reads none of your medications."
        case .unavailable: "This device keeps no Health data."
        case .failed: "Health couldn't ask just now. Try again."
        }
    }

    /// Whether the person shares some medications, so the app reads their doses while its switch is
    /// on.
    var isInUse: Bool {
        switch self {
        case .shared, .confirming: true
        case .checking, .noneShared, .noneSharedAfterTap, .asking, .answered, .unavailable, .failed: false
        }
    }
}
