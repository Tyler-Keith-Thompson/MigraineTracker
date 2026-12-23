import Afluent
import DesignSystem
import HealthService
import os
import SwiftUI

// Beside the Health section rather than in it: HealthKit asks about medications in a sheet of its
// own, one by one, and shows it each time, so the person can change which they share; the Health
// section's sheet shows once. Rejected: one button for both (two sheets in a row, and no way back to
// the medications' alone).
/// The settings screen's offer to learn from the medication doses the person logs in Health: a
/// heading, one line on what is read, and a large button that shows HealthKit's sheet, where the
/// person picks which medications to share.
///
/// Once the person shares some, the section says how many and the button changes which. On a device
/// without Health data it says so. The app only reads doses and never writes one, and works the same
/// whatever the person picks.
struct MedicationSection: View {
    /// Where the person's answer stands, the settings' own.
    @Binding var step: MedicationStep
    // The settings' own, resolved in their container: SwiftUI builds this section from their
    // `body`, outside any container.
    /// The service that asks for the medications.
    let healthService: HealthService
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
        case .checking, .noneShared, .asking:
            askButton("Use your medications for predictions")
        case .shared(let count):
            words("Headfront reads the doses of \(count) \(count == 1 ? "medication" : "medications") you share.")
            askButton("Change which medications")
        case .failed:
            words("Health couldn't ask just now. Try again.")
            askButton("Use your medications for predictions")
        case .unavailable:
            words("This device keeps no Health data.")
        }
    }

    private func askButton(_ title: String) -> some View {
        Button { step = .asking } label: {
            Text(title)
        }
        .buttonStyle(.compact)
        .tint(Color.front)
        // While the section finds out what the person shares, and once asked, until they answer
        // HealthKit's sheet.
        .disabled(step == .checking || step == .asking)
        .accessibilityLabel(title)
        .accessibilityHint("Shows the Health app's list of your medications to pick from.")
        .accessibilityIdentifier("useMedications")
    }

    private func words(_ text: String) -> some View {
        InlineNote(text)
            .leadingReadableWidth()
            .accessibilityIdentifier("medicationsAnswer")
    }
}

/// Where the medication section stands: what the person shares, or that the question is up.
enum MedicationStep: Hashable {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "MedicationStep")

    /// The section is finding out which medications the person shares.
    case checking
    /// The person shares none, or wasn't asked: the section offers to ask.
    case noneShared
    /// The person shares `count` medications: the section offers to change which.
    case shared(count: Int)
    /// HealthKit's sheet is showing.
    case asking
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
    /// Finds out which medications the person shares when checking, asks when they tapped, and
    /// returns where the section stands after; nil when there is nothing to do or the wait was
    /// cancelled.
    ///
    /// - Parameter healthService: The service that asks.
    /// - Returns: The step after this one, or nil.
    func outcome(healthService: HealthService) async -> MedicationStep? {
        switch self {
        case .checking:
            let access: MedicationAccess
            do {
                access = try await healthService.medicationAccess().execute()
            } catch is CancellationError {
                Self.logger.debug("Checking the medications was cancelled")
                return nil
            } catch {
                // HealthKit couldn't say: offer to ask, which shows the person what they share.
                Self.logger.notice("Checking the medications failed: \(String(describing: error), privacy: .public)")
                access = .noneShared
            }
            guard !Task.isCancelled else { return nil }
            return MedicationStep(access)
        case .asking:
            let next: MedicationStep
            do {
                try await healthService.requestMedicationAuthorization().execute()
                // HealthKit doesn't say what the person picked; the check reads it.
                next = .checking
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
        case .noneShared, .shared, .unavailable, .failed:
            return nil
        }
    }

    /// Whether the app reads the doses of some medications the person shares.
    var isInUse: Bool {
        if case .shared = self { true } else { false }
    }
}
