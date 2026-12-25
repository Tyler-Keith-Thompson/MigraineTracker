import DesignSystem
import MigraineLog
import SwiftUI

// A module of its own, as TriggerPicker is, since Home logs with it and History's log changes an
// entry's kind with it, and one feature never depends on another.
/// The panel that asks which kind of pain: large buttons for each kind, then, for joint pain, where
/// it is, which the person may skip, and for another kind, a short name.
///
/// A kind with nothing more to ask is handed to `pick` as soon as it is tapped. The step it shows,
/// and the name typed, are the screen's, so the screen's tests read them as they change. Home's
/// "Log another kind of pain" logs what is picked; History's log changes an entry to it, its kind
/// now shown chosen.
public struct PainKindPicker: View {
    /// What the panel asks, and the name typed for another kind of pain.
    @Binding var choice: Choice
    /// The kind the entry is now, shown chosen, or nil when there is none yet.
    let current: PainKind?
    /// What picking a kind does, which the buttons' words say.
    let purpose: Purpose
    /// Whether a pick is being saved, which turns every button off.
    let isBusy: Bool
    /// Hands over the kind the person picked.
    let pick: (PainKind) -> Void
    /// Closes the panel and picks nothing.
    let cancel: () -> Void
    @ScaledSpacing(.betweenItems) private var spacing
    @ScaledMetric(relativeTo: .body) private var fieldHeight: CGFloat = 44
    @FocusState private var nameFocused: Bool

    /// The panel at the step `choice` holds.
    ///
    /// - Parameters:
    ///   - choice: What the panel asks, and the name typed so far.
    ///   - current: The kind shown chosen; none unless given.
    ///   - purpose: What picking a kind does; logging unless given.
    ///   - isBusy: Whether a pick is being saved, which turns every button off; false unless given.
    ///   - pick: Hands over the kind the person picked.
    ///   - cancel: Closes the panel and picks nothing.
    public init(
        choice: Binding<Choice>,
        current: PainKind? = nil,
        purpose: Purpose = .logging,
        isBusy: Bool = false,
        pick: @escaping (PainKind) -> Void,
        cancel: @escaping () -> Void
    ) {
        _choice = choice
        self.current = current
        self.purpose = purpose
        self.isBusy = isBusy
        self.pick = pick
        self.cancel = cancel
    }

    public var body: some View {
        Card {
            VStack(alignment: .leading, spacing: spacing) {
                Text(choice.step.question)
                    .font(.sectionHeading)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                switch choice.step {
                case .kind:
                    option("Migraine", isChosen: current == .migraine) { pick(.migraine) }
                    option("Headache", isChosen: current == .headache) { pick(.headache) }
                    option("Joint pain", isChosen: current?.isJointPain == true) { choice.step = .jointLocation }
                    option("Back pain", isChosen: current == .backPain) { pick(.backPain) }
                    option("Other", isChosen: current?.otherName != nil, hint: "Asks for its name.") { choice.step = .name(nil) }
                case .jointLocation:
                    ForEach(JointLocation.allCases, id: \.self) { location in
                        option(location.title, label: PainKind.jointPain(location).title, isChosen: current == .jointPain(location)) {
                            pick(.jointPain(location))
                        }
                    }
                    option("Don't say where", label: "Joint pain, without saying where", isChosen: current == .jointPain(nil)) {
                        pick(.jointPain(nil))
                    }
                case .name(let problem):
                    nameField(problem)
                }
                cancelButton
            }
            .disabled(isBusy)
        }
        .accessibilityIdentifier("painKindPicker")
    }

    private func nameField(_ problem: InvalidPainName?) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.choice, style: .continuous)
        return VStack(alignment: .leading, spacing: spacing) {
            TextField("Like sinus pain", text: $choice.name)
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .padding(spacing)
                .frame(minHeight: fieldHeight)
                .background(shape.fill(Color.surface))
                .overlay { shape.strokeBorder(Color.inkMuted, lineWidth: 1) }
                .submitLabel(.done)
                .focused($nameFocused)
                .onSubmit(pickNamed)
                .accessibilityLabel("Name of the pain")
                .accessibilityIdentifier("painName")
            if let problem {
                Text(problem.words)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.signal)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("painNameProblem")
            }
            Button(purpose.nameAction, action: pickNamed)
                .buttonStyle(.compact)
                .accessibilityLabel(purpose.nameAction)
                .accessibilityHint(purpose.nameHint)
                .accessibilityIdentifier("pickPainName")
        }
        .onAppear { nameFocused = true }
    }

    /// Picks the kind named as typed, or says why the name won't do.
    private func pickNamed() {
        do throws(InvalidPainName) {
            pick(.other(name: try PainName(choice.name)))
        } catch {
            choice.step = .name(error)
            AccessibilityNotification.Announcement(error.words).post()
        }
    }

    // Choices rather than buttons of their own, as each is one of a few answers to the question
    // above them; the whole width is the target.
    private func option(
        _ title: String,
        label: String? = nil,
        isChosen: Bool,
        hint: String = "",
        action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action)
            .buttonStyle(.choice(isSelected: isChosen))
            .accessibilityLabel(label ?? title)
            .accessibilityHint(hint)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var cancelButton: some View {
        Button("Cancel", action: cancel)
            .buttonStyle(.text)
            .accessibilityLabel("Cancel")
            .accessibilityHint(purpose.cancelHint)
    }
}

extension PainKindPicker {
    /// Where the person is in the panel: what it asks, and the name typed so far.
    public struct Choice: Hashable, Sendable {
        /// What the panel asks.
        public var step: Step
        /// The name typed for another kind of pain.
        public var name: String

        /// The panel at `step`, with `name` typed.
        ///
        /// - Parameters:
        ///   - step: What the panel asks; which kind, unless given.
        ///   - name: The name typed for another kind of pain; none unless given.
        public init(step: Step = .kind, name: String = "") {
            self.step = step
            self.name = name
        }
    }

    /// What the panel asks: a case for each step.
    public enum Step: Hashable, Sendable {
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

    /// What picking a kind does, which the buttons' words say.
    public enum Purpose: Hashable, Sendable {
        /// Logs pain of the kind picked, starting now.
        case logging
        /// Changes an entry already logged to the kind picked.
        case changing

        /// The words of the button under the name.
        var nameAction: String {
            switch self {
            case .logging: "Log it"
            case .changing: "Use this name"
            }
        }

        /// What VoiceOver adds to that button.
        var nameHint: String {
            switch self {
            case .logging: "Logs pain with this name."
            case .changing: "Changes it to pain with this name."
            }
        }

        /// What VoiceOver adds to Cancel.
        var cancelHint: String {
            switch self {
            case .logging: "Closes this without logging anything."
            case .changing: "Closes this and keeps the kind as it was."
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

extension PainKind {
    /// Whether it is joint pain, wherever it is.
    fileprivate var isJointPain: Bool {
        if case .jointPain = self { true } else { false }
    }

    /// The name of another kind, or nil for a kind the app lists.
    fileprivate var otherName: PainName? {
        if case .other(let name) = self { name } else { nil }
    }
}
