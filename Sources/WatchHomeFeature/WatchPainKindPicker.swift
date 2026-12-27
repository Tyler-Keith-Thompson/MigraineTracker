import Announcements
import Foundation
import MigraineLog
import SwiftUI

// PainKindFeature's PainKindPicker at the watch's size, its words and steps repeated: that one draws
// with DesignSystem, which builds for iOS alone.
/// The sheet that asks which kind of pain to log: a large button for each kind, then, for joint pain,
/// where it is, which the person may skip, and for another kind, a short name. A kind that probably
/// repeats an entry is asked about before it is logged again.
///
/// A kind with nothing more to ask is handed to `pick` as soon as it is tapped. The step it shows, and
/// the name entered, are the screen's, so the screen's tests read them as they change.
struct WatchPainKindPicker: View {
    /// What the sheet asks, and the name entered for another kind of pain.
    @Binding var choice: Choice
    /// How the question about a repeat writes when the entry started.
    let timeOfDay: Date.FormatStyle
    /// Has VoiceOver say why a name won't do.
    let announcements: AnnouncementService
    /// Hands over the kind the person picked.
    let pick: (PainKind) -> Void
    /// Hands over the kind to log although it probably repeats an entry.
    let logAnother: (PainKind) -> Void
    /// Closes the sheet and logs nothing.
    let cancel: () -> Void
    // Well over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title3) private var minimumHeight: CGFloat = 52
    /// What the sheet scrolls to once a name won't do.
    private static let problemID = "problem"
    // Whether VoiceOver is on the question, where each new one takes it: the button it was on is gone.
    @AccessibilityFocusState private var isQuestionFocused: Bool

    var body: some View {
        let question = choice.step.question(timeOfDay)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: WatchSpacing.betweenItems) {
                    Text(question)
                        .font(.watchWords)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($isQuestionFocused)
                        .accessibilityIdentifier("painKindQuestion")
                    answers
                    button("Cancel", hint: "Closes this without logging anything.", action: cancel)
                }
            }
            // At the largest text sizes the words can land below the edge, out of sight of the tap.
            .onChange(of: choice.step) { _, step in
                if case .name(.some) = step { proxy.scrollTo(Self.problemID) }
            }
        }
        // A new question starts at the top, wherever the last one was scrolled to.
        .id(question)
        .onChange(of: question) { isQuestionFocused = true }
        // Opaque, as the log button's blue would otherwise show through behind the words.
        .presentationBackground(.black)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("painKindPicker")
    }

    @ViewBuilder private var answers: some View {
        switch choice.step {
        case .kind:
            button("Migraine") { pick(.migraine) }
            button("Headache") { pick(.headache) }
            button("Joint pain", hint: "Asks where it is.") { choice.step = .jointLocation }
            button("Back pain") { pick(.backPain) }
            button("Other", hint: "Asks for its name.") { choice.step = .name(nil) }
        case .jointLocation:
            ForEach(JointLocation.allCases, id: \.self) { location in
                button(location.title, label: PainKind.jointPain(location).title) { pick(.jointPain(location)) }
            }
            button("Don't say where", label: "Joint pain, without saying where") { pick(.jointPain(nil)) }
        case .name(let problem):
            nameField(problem)
        case .repeated(let entry):
            button("Log another", hint: "Logs it, starting now.") { logAnother(entry.kind) }
        }
    }

    // The name is logged by the button alone, never as the watch's text input closes: dictation and
    // Scribble mishear, and the person sees the name here first.
    @ViewBuilder private func nameField(_ problem: InvalidPainName?) -> some View {
        // The system's own placeholder is too faint to read at a glance.
        TextField(text: $choice.name, prompt: Text("Like sinus pain").foregroundStyle(Color.primary.opacity(0.75))) {
            Text("Name of the pain")
        }
        .font(.watchWords)
        .frame(minHeight: minimumHeight)
        .accessibilityLabel("Name of the pain")
        .accessibilityIdentifier("painName")
        if let problem {
            Text(problem.words)
                .font(.watchWords)
                .foregroundStyle(Color.watchSignal)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("painNameProblem")
                .id(Self.problemID)
        }
        button("Log it", hint: "Logs pain with this name.", action: pickNamed)
    }

    /// Picks the kind named as entered, or says why the name won't do.
    private func pickNamed() {
        do throws(InvalidPainName) {
            pick(.other(name: try PainName(choice.name)))
        } catch {
            choice.step = .name(error)
            announcements.announce(error.words)
        }
    }

    private func button(
        _ title: String,
        label: String? = nil,
        hint: String = "",
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.watchAction)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: minimumHeight)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(label ?? title)
        .accessibilityHint(hint)
    }
}

extension WatchPainKindPicker {
    /// Where the person is in the sheet: what it asks, and the name entered so far.
    struct Choice: Hashable, Sendable {
        /// What the sheet asks.
        var step = Step.kind
        /// The name entered for another kind of pain. A new one clears what was wrong with the last.
        var name = "" {
            didSet {
                guard name != oldValue, case .name = step else { return }
                step = .name(nil)
            }
        }
    }

    /// What the sheet asks: a case for each step.
    enum Step: Hashable, Sendable {
        /// Which kind of pain.
        case kind
        /// Where the joint pain is.
        case jointLocation
        /// The name of another kind of pain, and why the last one tried won't do, if it didn't.
        case name(InvalidPainName?)
        /// Whether to log pain that probably repeats this entry.
        case repeated(MigraineEntry)

        /// The question at the top of the sheet, an entry's start written with `timeOfDay`.
        func question(_ timeOfDay: Date.FormatStyle) -> String {
            switch self {
            case .kind: "What kind of pain?"
            case .jointLocation: "Where is the joint pain?"
            case .name: "What do you call it?"
            case .repeated(let entry): entry.repeatQuestion(timeOfDay)
            }
        }
    }
}

extension InvalidPainName {
    /// What the sheet says of a name that won't do.
    fileprivate var words: String {
        switch self {
        case .empty: "Type a name first."
        case .tooLong: "That name is too long. Try a shorter one."
        }
    }
}
