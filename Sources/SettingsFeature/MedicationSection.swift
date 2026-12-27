import Afluent
import Clocks
import DesignSystem
import HealthService
import os
import SwiftUI
import UsageAnalytics

// Beside the Health section rather than in it: HealthKit asks about medications in a sheet of its
// own, one by one, whenever Health holds one the person hasn't decided on. Rejected: one button for
// both (two sheets in a row, and no way back to the medications' alone).
/// The settings screen's offer to learn from the medication doses the person logs in Health: a
/// heading, one line on what is read, and a large button that shows HealthKit's sheet, where the
/// person picks which medications to share. HealthKit asks about each medication only once: with none
/// left to decide on it shows nothing, and the section says so and where to change what is shared.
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

    // By what is shared, not by step: while HealthKit is asked and its answer read, the controls that
    // were showing stay, their button disabled, rather than being swapped for others and back.
    @ViewBuilder private var answer: some View {
        if step.shown == .unavailable {
            words
        } else if let count = step.sharedCount {
            DataUseControls(source: .medications, use: use) {
                InlineNote(MedicationStep.shared(count: count).words(isOn: use.isOn) ?? "")
                    .leadingReadableWidth()
                    .accessibilityIdentifier("medicationsAnswer")
                if use.isOn {
                    howToChange
                    askButton("Change which medications", identifier: "changeMedications")
                }
            }
        } else {
            if step.shown.saysHowToChange { howToChange } else { words }
            askButton("Use your medications for predictions", identifier: "useMedications")
        }
    }

    /// That Health didn't show its list and where to change what is shared, with a button that opens
    /// the Health app where it can be opened, once a tap ended so.
    @ViewBuilder private var howToChange: some View {
        if step.shown.saysHowToChange, let words = step.words(isOn: use.isOn) {
            InlineNote(words)
                .leadingReadableWidth()
                .accessibilityIdentifier("medicationsNotShown")
            // The words on removing the access, once shown, have the same button under them.
            if use.opensRemoval && !(step.sharedCount != nil && use.showsRemoval.wrappedValue) {
                Button(action: use.openRemoval) {
                    Text(DataUseSwitched.Source.medications.removalButtonTitle)
                }
                .buttonStyle(.compact)
                .tint(Color.front)
                .accessibilityLabel(DataUseSwitched.Source.medications.removalButtonTitle)
                .accessibilityHint(DataUseSwitched.Source.medications.removalButtonHint)
                .accessibilityIdentifier("medicationsOpenHealth")
            }
        }
    }

    private func askButton(_ title: String, identifier: String) -> some View {
        Button { step = .asking(from: step) } label: {
            Text(title)
        }
        .buttonStyle(.compact)
        .tint(Color.front)
        // While the section finds out what the person shares, and once asked, until they answer
        // HealthKit's sheet.
        .disabled(step.isBusy)
        .accessibilityLabel(title)
        .accessibilityHint("Asks the Health app to show your medications to pick from.")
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

// The step a tap started from stays inside asking and answered, so the section goes on showing it.
/// Where the medication section stands: what the person shares, or that the question is up.
indirect enum MedicationStep: SettingsStep {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "MedicationStep")

    // HealthKit shows its list only while Health holds a medication the person hasn't decided on, and
    // otherwise returns within hundredths of a second, without throwing, though its header says the
    // person is always asked. Nobody reads and answers a sheet, which takes about half a second to
    // rise, within a second.
    /// The least time in which a person could have answered HealthKit's list: an answer that came
    /// sooner, and changed nothing, came without the list.
    static let soonestAnswer = Duration.seconds(1)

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
    /// The person tapped to pick, and HealthKit's sheet is showing, if it shows; the section goes on
    /// showing the step it was tapped from.
    case asking(from: MedicationStep)
    // Apart from checking, which the page starts as it opens: what this one ends in answers the
    // person's tap.
    /// HealthKit is done asking: the section finds out what the person shares now, showing the step it
    /// was tapped from. `tooSoon` is whether that took less than ``soonestAnswer``.
    case answered(from: MedicationStep, tooSoon: Bool)
    /// HealthKit was done before the person could have answered and they share what they did before,
    /// `count` medications, 0 for none, so its list didn't show: the section says so and where to
    /// change what is shared, until they leave the page.
    case listNotShown(count: Int)
    /// The device keeps no Health data.
    case unavailable
    /// HealthKit couldn't ask, while the person shares `count` medications, 0 for none or not known:
    /// the section says so, where to change what is shared, and offers to ask again.
    case failed(count: Int)

    /// Where the section stands once the access is `access`.
    init(_ access: MedicationAccess) {
        switch access {
        case .unavailable: self = .unavailable
        case .noneShared: self = .noneShared
        case .shared(let count): self = .shared(count: count)
        }
    }

    /// The step whose controls and words the section shows: the one the person tapped from while
    /// HealthKit is asked and its answer read, this one otherwise.
    var shown: MedicationStep {
        switch self {
        case .asking(let step), .answered(let step, _): step.shown
        case .checking, .noneShared, .noneSharedAfterTap, .shared, .confirming, .listNotShown, .unavailable, .failed: self
        }
    }

    /// How many medications the person shares, as far as the section knows; nil for none or not known.
    var sharedCount: Int? {
        switch shown {
        case .shared(let count), .confirming(let count), .listNotShown(let count), .failed(let count): count > 0 ? count : nil
        case .checking, .noneShared, .noneSharedAfterTap, .asking, .answered, .unavailable: nil
        }
    }

    /// Whether the section waits on HealthKit, so its button asks nothing.
    var isBusy: Bool {
        switch self {
        case .checking, .asking, .answered: true
        case .noneShared, .noneSharedAfterTap, .shared, .confirming, .listNotShown, .unavailable, .failed: false
        }
    }

    /// Whether the section says that Health didn't show its list and where to change what is shared.
    var saysHowToChange: Bool {
        switch self {
        case .listNotShown, .failed: true
        case .checking, .noneShared, .noneSharedAfterTap, .shared, .confirming, .asking, .answered, .unavailable: false
        }
    }

    /// This step without what a tap ended in, for once the person leaves the page or moves on: what they
    /// share, or that none is.
    var withoutAnswer: MedicationStep {
        switch self {
        case .noneSharedAfterTap: .noneShared
        case .listNotShown, .failed: sharedCount.map { .shared(count: $0) } ?? .noneShared
        case .checking, .noneShared, .shared, .confirming, .asking, .answered, .unavailable: self
        }
    }

    // SettingsView runs it from the step, on the whole screen rather than the page, so the list says
    // whether medications are read, the button is drawn as pressed before HealthKit's sheet shows,
    // and leaving the settings mid-question stops waiting for the answer.
    /// Finds out which medications the person shares when checking or once they answered, asks when
    /// they tapped, and returns where the section stands after; nil when there is nothing to do or the
    /// wait was cancelled.
    ///
    /// - Parameters:
    ///   - healthService: The service that asks.
    ///   - clock: The clock HealthKit's answer is timed by.
    /// - Returns: The step after this one, or nil.
    func outcome(healthService: HealthService, clock: AnyClock<Duration>) async -> MedicationStep? {
        switch self {
        case .checking, .confirming, .answered:
            let access: MedicationAccess?
            do {
                access = try await healthService.medicationAccess().execute()
            } catch is CancellationError {
                Self.logger.debug("Checking the medications was cancelled")
                return nil
            } catch {
                // HealthKit couldn't say: offer to ask.
                Self.logger.notice("Checking the medications failed: \(String(describing: error), privacy: .public)")
                access = nil
            }
            guard !Task.isCancelled else { return nil }
            return step(reading: access)
        case .asking(let previous):
            let next: MedicationStep
            let start = clock.now
            do {
                try await healthService.requestMedicationAuthorization().execute()
                // HealthKit doesn't say what the person picked; the next step reads it.
                next = .answered(from: previous, tooSoon: start.duration(to: clock.now) < Self.soonestAnswer)
            } catch is CancellationError {
                Self.logger.debug("Asking for the medications was cancelled")
                return nil
            } catch HealthServiceError.unavailable {
                next = .unavailable
            } catch {
                Self.logger.error("Asking for the medications failed: \(String(describing: error), privacy: .public)")
                next = .failed(count: previous.sharedCount ?? 0)
            }
            guard !Task.isCancelled else { return nil }
            return next
        case .noneShared, .noneSharedAfterTap, .shared, .listNotShown, .unavailable, .failed:
            return nil
        }
    }

    /// Where the section stands once it read `access`, nil when HealthKit couldn't say: that none is
    /// shared is said only when read, and only to a person whose tap led here, and that the list didn't
    /// show only when they share as many as before.
    private func step(reading access: MedicationAccess?) -> MedicationStep {
        if case .answered(let previous, tooSoon: true) = self {
            let count = previous.sharedCount ?? 0
            switch access {
            case nil: return .listNotShown(count: count)
            case .noneShared where count == 0: return .listNotShown(count: 0)
            case .shared(count): return .listNotShown(count: count)
            case .noneShared, .shared, .unavailable: break
            }
        }
        guard let access else { return .noneShared }
        return access == .noneShared && self != .checking ? .noneSharedAfterTap : MedicationStep(access)
    }

    // A switch turned back on that stays in use says so itself, with its own value.
    /// Whether the person was asked, or picked in HealthKit's sheet, or the switch they turned back on
    /// goes away.
    func announces(_ next: MedicationStep) -> Bool {
        switch self {
        // Reading the answer still shows the words from before the tap.
        case .asking: next.shown == next
        case .answered: true
        case .confirming: !next.isInUse
        case .checking, .noneShared, .noneSharedAfterTap, .shared, .listNotShown, .unavailable, .failed: false
        }
    }

    /// What the section says of where it stands, or nil while it only offers to ask or finds out what
    /// is shared; while it asks, what it said before.
    ///
    /// - Parameter isOn: Whether the app's own switch for the medications is on.
    func words(isOn: Bool) -> String? {
        switch shown {
        case .checking, .noneShared, .asking, .answered: nil
        case .noneSharedAfterTap: "No medications shared."
        case .shared(let count), .confirming(let count):
            isOn
                ? "Headfront reads the doses of \(count) \(count == 1 ? "medication" : "medications") you share."
                : "Off. Headfront reads none of your medications."
        case .listNotShown: "Health didn't show its list, as it asks about each medication only once. \(Self.howToChange)"
        case .unavailable: "This device keeps no Health data."
        case .failed: "Health couldn't show its list just now. Try again. \(Self.howToChange)"
        }
    }

    // Not the Health app's list of apps, which leaves out one that reads only medications.
    /// Where the person changes which medications the app reads, whether or not HealthKit asks.
    private static let howToChange = """
        To change which Headfront reads, open Medications in the Health app, pick one, then tap Data Sources & Access.
        """

    /// Whether the person shares some medications, so the app reads their doses while its switch is
    /// on.
    var isInUse: Bool { sharedCount != nil }
}
