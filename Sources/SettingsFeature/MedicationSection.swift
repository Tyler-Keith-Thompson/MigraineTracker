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
    private static let logger = Logger(subsystem: "SettingsFeature", category: "MedicationSection")
    /// Where the person's answer stands, the settings' own.
    @Binding var step: MedicationStep
    // The settings' own, resolved in their container: SwiftUI builds this section from their
    // `body`, outside any container.
    /// The service that asks for the medications.
    let healthService: HealthService
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var rowHeight: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            Text("Your medications")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("""
                Headfront can learn whether the doses you log in the Health app come before your pain. \
                You pick which medications it reads, and it keeps nothing.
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

    /// Finds out which medications the person shares when `step` is checking, asks when they
    /// tapped, and shows where it stands.
    private func work(from step: MedicationStep) async {
        switch step {
        case .checking:
            let access: MedicationAccess
            do {
                access = try await healthService.medicationAccess().execute()
            } catch is CancellationError {
                Self.logger.debug("Checking the medications was cancelled")
                return
            } catch {
                // HealthKit couldn't say: offer to ask, which shows the person what they share.
                Self.logger.notice("Checking the medications failed: \(String(describing: error), privacy: .public)")
                access = .noneShared
            }
            guard !Task.isCancelled else { return }
            self.step = MedicationStep(access)
        case .asking:
            let next: MedicationStep
            do {
                try await healthService.requestMedicationAuthorization().execute()
                // HealthKit doesn't say what the person picked; the check reads it.
                next = .checking
            } catch is CancellationError {
                Self.logger.debug("Asking for the medications was cancelled")
                return
            } catch HealthServiceError.unavailable {
                next = .unavailable
            } catch {
                Self.logger.error("Asking for the medications failed: \(String(describing: error), privacy: .public)")
                next = .failed
            }
            guard !Task.isCancelled else { return }
            self.step = next
        case .noneShared, .shared, .unavailable, .failed:
            return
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
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: rowHeight)
        }
        .buttonStyle(.bordered)
        .tint(Color.textPrimary)
        // While the section finds out what the person shares, and once asked, until they answer
        // HealthKit's sheet.
        .disabled(step == .checking || step == .asking)
        .accessibilityLabel(title)
        .accessibilityHint("Shows the Health app's list of your medications to pick from.")
        .accessibilityIdentifier("useMedications")
    }

    private func words(_ text: String) -> some View {
        Text(text)
            .font(.title2Regular)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("medicationsAnswer")
    }
}

/// Where the medication section stands: what the person shares, or that the question is up.
enum MedicationStep: Hashable {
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
}
