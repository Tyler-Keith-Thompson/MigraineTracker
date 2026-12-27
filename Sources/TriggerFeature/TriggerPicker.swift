import Announcements
import DesignSystem
import MigraineLog
import MigraineLogging
import SwiftUI

// A module of its own rather than a copy in each screen, as Undo is: Home and History offer the same
// grid, with its name field and its failure, and two copies of it would drift apart.
/// The question a screen asks once an entry is logged, "Anything that came before it?", over a grid
/// of large toggles: one for each trigger the app lists, then Other, which asks for a short name.
///
/// Each toggle saves its trigger on the entry as soon as it is tapped, through the selection, whose
/// save the screen runs (``/MigraineLogging/TriggerSelection/outcome(log:)``); while it runs the
/// toggles are off. Once it ends, a line under them says what is saved now (``/DesignSystem/SavedNote``),
/// until the next tap; one that fails leaves the toggles as they were, with a short line saying so.
/// VoiceOver says either line as it appears.
/// Other, once named, shows the name, and a tap on it takes the name off. Nothing here is required:
/// the screen goes on whatever is tapped. The toggles sit two to a row, and in one column at the
/// accessibility text sizes. A toggle that is on differs by more than its color: bold text, a fill,
/// a thicker outline, a check mark, and VoiceOver's "selected" (`ChoiceButtonStyle`).
///
/// The selection and the name being typed are the screen's, so the screen's tests read them as they
/// change.
public struct TriggerPicker: View {
    /// Where the entry's triggers stand.
    @Binding var selection: TriggerSelection
    /// The name being typed for Other, while its field shows.
    @Binding var naming: Naming?
    // The screen's own: a screen builds this view from its `body`, outside any container.
    /// Has VoiceOver say what a tap ended in.
    let announcements: AnnouncementService
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.betweenItems) private var spacing
    @ScaledSpacing(.withinItem) private var symbolSpacing
    @ScaledMetric(relativeTo: .body) private var fieldHeight: CGFloat = 44
    @FocusState private var nameFocused: Bool

    /// The question and its toggles over `selection`, with the name typed for Other in `naming`.
    ///
    /// - Parameters:
    ///   - selection: Where the entry's triggers stand, which a tap moves on.
    ///   - naming: The name being typed for Other, or nil while its field is closed.
    ///   - announcements: Has VoiceOver say what a save ended in, and why a name won't do.
    public init(selection: Binding<TriggerSelection>, naming: Binding<Naming?>, announcements: AnnouncementService) {
        _selection = selection
        _naming = naming
        self.announcements = announcements
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            SectionHeading("Anything that came before it?")
            // Rows of an HStack rather than a LazyVGrid: a lazy grid in a ScrollView settles its
            // height a frame late, moving what's under it, and nine toggles gain nothing from it.
            VStack(spacing: spacing) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: spacing) {
                        ForEach(row, id: \.self, content: toggle)
                        // Holds a short last row's toggle to its column's width.
                        ForEach(row.count ..< columnCount, id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 0).accessibilityHidden(true)
                        }
                    }
                    // As tall as its tallest toggle, which each toggle then fills.
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let naming {
                nameField(naming)
            }
            outcome
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("triggerPicker")
        // VoiceOver says the line that appears, which a person who can't see it would otherwise miss.
        .onChange(of: selection) {
            guard let words = selection.outcomeWords else { return }
            announcements.announce(words)
        }
    }

    // While a save runs, the line it will show holds its place unseen, so what is under the toggles
    // stays put from one tap to the next; it shows only once the save has ended.
    /// The line under the toggles: what is saved now, or that the last save failed.
    @ViewBuilder private var outcome: some View {
        switch selection {
        case .saved:
            EmptyView()
        case .saving(_, let chosen):
            SavedNote(chosen.savedWords)
                .hidden()
                .accessibilityHidden(true)
        case .changed(let entry):
            SavedNote(entry.triggers.savedWords)
                .accessibilityIdentifier("triggersSaved")
        case .notSaved:
            Text(TriggerSelection.notSavedWords)
                .font(.bodyRegular)
                .foregroundStyle(Color.signal)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("triggersNotSaved")
        }
    }

    // Names that run longer than a period's fit two to a row up to the largest standard size; at the
    // accessibility sizes one, so a name wraps between words rather than inside one.
    /// How many toggles go in a row at the person's text size.
    private var columnCount: Int {
        dynamicTypeSize.isAccessibilitySize ? 1 : 2
    }

    /// The toggles, a row of `columnCount` at a time: each trigger, then Other.
    private var rows: [[Choice]] {
        let toggles = Trigger.allCases.map(Choice.trigger) + [.other]
        return stride(from: 0, to: toggles.count, by: columnCount).map { Array(toggles[$0 ..< min($0 + columnCount, toggles.count)]) }
    }

    @ViewBuilder private func toggle(_ choice: Choice) -> some View {
        switch choice {
        case .trigger(let trigger):
            chip(trigger.title, isOn: selection.shown.common.contains(trigger)) {
                selection = selection.choosing(selection.shown.toggling(trigger))
            }
        case .other:
            otherChip
        }
    }

    /// Other: opens the field for its name, or, once named, shows the name and takes it off.
    @ViewBuilder private var otherChip: some View {
        if let name = selection.shown.other {
            chip("Other: \(name.description)", isOn: true) {
                var triggers = selection.shown
                triggers.other = nil
                selection = selection.choosing(triggers)
            }
        } else {
            chip("Other", isOn: false, hint: naming == nil ? "Asks for its name." : "Closes the field for its name.") {
                naming = naming == nil ? Naming() : nil
            }
        }
    }

    private func chip(_ title: String, isOn: Bool, hint: String = "", action: @escaping () -> Void) -> some View {
        // Over the words at the accessibility sizes, where beside them it leaves too little width for
        // the longest word, which then breaks inside.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: symbolSpacing))
            : AnyLayout(HStackLayout(spacing: symbolSpacing))
        return Button(action: action) {
            layout {
                // Decoration: the "selected" trait says it to VoiceOver.
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.bodyEmphasized)
                        .accessibilityHidden(true)
                }
                Text(title)
            }
        }
        .buttonStyle(.choice(isSelected: isOn))
        .disabled(selection.isSaving)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("trigger")
    }

    private func nameField(_ naming: Naming) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.choice, style: .continuous)
        return VStack(alignment: .leading, spacing: spacing) {
            TextField("Like a long drive", text: Binding { naming.text } set: { self.naming?.text = $0 })
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .padding(spacing)
                .frame(minHeight: fieldHeight)
                .background(shape.fill(Color.raised))
                .overlay { shape.strokeBorder(Color.inkMuted, lineWidth: 1) }
                .submitLabel(.done)
                .focused($nameFocused)
                .onSubmit(addNamed)
                .accessibilityLabel("Name of what came before it")
                .accessibilityIdentifier("triggerName")
            if let problem = naming.problem {
                Text(problem.words)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.signal)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("triggerNameProblem")
            }
            Button("Add it", action: addNamed)
                .buttonStyle(.compact)
                .disabled(selection.isSaving)
                .accessibilityLabel("Add it")
                .accessibilityHint("Adds what you typed.")
            Button("Cancel") { self.naming = nil }
                .buttonStyle(.text)
                .accessibilityLabel("Cancel")
        }
        .onAppear { nameFocused = true }
    }

    /// Saves the name typed as Other, or says why it won't do.
    private func addNamed() {
        guard let naming else { return }
        do throws(InvalidTriggerName) {
            var triggers = selection.shown
            triggers.other = try TriggerName(naming.text)
            self.naming = nil
            selection = selection.choosing(triggers)
        } catch {
            self.naming?.problem = error
            announcements.announce(error.words)
        }
    }
}

extension TriggerPicker {
    /// The name typed for Other while its field shows, and why the last one tried won't do, if it
    /// didn't.
    public struct Naming: Hashable, Sendable {
        /// The name as typed so far.
        public var text = ""
        /// Why the last name tried won't do, or nil before one is tried or when it would.
        public var problem: InvalidTriggerName?

        /// An empty field.
        public init() {}
    }
}

// The pain picker on Home says the same of a name for a kind, in its own words: a few lines repeated
// rather than a module both would depend on for them.
extension InvalidTriggerName {
    /// What the field says of a name that won't do.
    fileprivate var words: String {
        switch self {
        case .empty: "Type a name first."
        case .tooLong: "That name is too long. Try a shorter one."
        }
    }
}

extension TriggerPicker {
    /// One toggle of the grid: a trigger the app lists, or Other.
    fileprivate enum Choice: Hashable {
        case trigger(Trigger)
        case other
    }
}
