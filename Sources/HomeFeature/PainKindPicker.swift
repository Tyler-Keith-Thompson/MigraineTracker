import DesignSystem
import MigraineLog
import SwiftUI

/// The panel "Log another kind of pain" opens on the home screen: large buttons for each kind, then,
/// for joint pain, where it is, which the person may skip, and for another kind, a short name.
///
/// A kind with nothing more to ask is handed to `pick` as soon as it is tapped. The step it shows,
/// and the name typed, are the screen's, so the screen's tests read them as they change.
struct PainKindPicker: View {
    /// What the panel asks, and the name typed for another kind of pain.
    @Binding var choice: Choice
    /// Logs the kind the person picked.
    let pick: (PainKind) -> Void
    /// Closes the panel without logging anything.
    let cancel: () -> Void
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(choice.step.question)
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            switch choice.step {
            case .kind:
                option("Migraine") { pick(.migraine) }
                option("Headache") { pick(.headache) }
                option("Joint pain") { choice.step = .jointLocation }
                option("Back pain") { pick(.backPain) }
                option("Other", hint: "Asks for its name.") { choice.step = .name(nil) }
            case .jointLocation:
                ForEach(JointLocation.allCases, id: \.self) { location in
                    option(location.title, label: PainKind.jointPain(location).title) { pick(.jointPain(location)) }
                }
                option("Don't say where", label: "Joint pain, without saying where") { pick(.jointPain(nil)) }
            case .name(let problem):
                nameField(problem)
            }
            cancelButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("painKindPicker")
    }

    private func nameField(_ problem: InvalidPainName?) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return VStack(alignment: .leading, spacing: spacing) {
            TextField("Like sinus pain", text: $choice.name)
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .padding(spacing)
                .frame(minHeight: buttonHeight)
                .overlay { shape.strokeBorder(Color.textSecondary, lineWidth: 2) }
                .submitLabel(.done)
                .focused($nameFocused)
                .onSubmit(logNamed)
                .accessibilityLabel("Name of the pain")
                .accessibilityIdentifier("painName")
            if let problem {
                Text(problem.words)
                    .font(.title2Regular)
                    .foregroundStyle(Color.actionDestructive)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("painNameProblem")
            }
            option("Log it", label: "Log pain with this name") { logNamed() }
        }
        .onAppear { nameFocused = true }
    }

    /// Logs the kind named as typed, or says why the name won't do.
    private func logNamed() {
        do throws(InvalidPainName) {
            pick(.other(name: try PainName(choice.name)))
        } catch {
            choice.step = .name(error)
            AccessibilityNotification.Announcement(error.words).post()
        }
    }

    // Outlined and full width, like Undo, so they read as lesser than the button that logs with one
    // tap; the whole width is the target.
    private func option(_ title: String, label: String? = nil, hint: String = "", action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button(action: action) {
            Text(title)
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .foregroundStyle(Color.actionSecondary)
                .overlay { shape.strokeBorder(Color.actionSecondary, lineWidth: 2) }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title)
        .accessibilityHint(hint)
    }

    private var cancelButton: some View {
        Button("Cancel", action: cancel)
            .font(.title2Bold)
            .frame(maxWidth: .infinity, minHeight: buttonHeight)
            .foregroundStyle(Color.textPrimary)
            .accessibilityLabel("Cancel")
            .accessibilityHint("Closes this without logging anything.")
    }
}

extension PainKindPicker {
    /// Where the person is in the panel: what it asks, and the name typed so far.
    struct Choice: Hashable {
        /// What the panel asks.
        var step = Step.kind
        /// The name typed for another kind of pain.
        var name = ""
    }

    /// What the panel asks: a case for each step.
    enum Step: Hashable {
        /// Which kind of pain.
        case kind
        /// Where the joint pain is.
        case jointLocation
        /// The name of another kind of pain, and why the last one tried won't do, if it didn't.
        case name(InvalidPainName?)

        /// The question at the top of the panel.
        var question: String {
            switch self {
            case .kind: "What kind of pain?"
            case .jointLocation: "Where is the joint pain?"
            case .name: "What do you call it?"
            }
        }
    }
}

// Settings says the same of a name for the main kind, in its own words: a few lines repeated rather
// than a module both screens would depend on for them.
extension InvalidPainName {
    /// What the panel says of a name that won't do.
    fileprivate var words: String {
        switch self {
        case .empty: "Type a name first."
        case .tooLong: "That name is too long. Try a shorter one."
        }
    }
}
