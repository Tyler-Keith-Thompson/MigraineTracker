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
/// toggles are off, and a save that fails leaves them as they were, with a short line saying so.
/// Other, once named, shows the name, and a tap on it takes the name off. Nothing here is required:
/// the screen goes on whatever is tapped. The toggles sit two to a row, and in one column at the
/// accessibility text sizes. A toggle that is on differs by more than its color: bold text, a fill,
/// a check mark, and VoiceOver's "selected".
///
/// The selection and the name being typed are the screen's, so the screen's tests read them as they
/// change.
public struct TriggerPicker: View {
    /// Where the entry's triggers stand.
    @Binding var selection: TriggerSelection
    /// The name being typed for Other, while its field shows.
    @Binding var naming: Naming?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    private let padding: CGFloat = 8
    @FocusState private var nameFocused: Bool

    /// The question and its toggles over `selection`, with the name typed for Other in `naming`.
    ///
    /// - Parameters:
    ///   - selection: Where the entry's triggers stand, which a tap moves on.
    ///   - naming: The name being typed for Other, or nil while its field is closed.
    public init(selection: Binding<TriggerSelection>, naming: Binding<Naming?>) {
        _selection = selection
        _naming = naming
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text("Anything that came before it?")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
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
                }
            }
            if let naming {
                nameField(naming)
            }
            if selection.failed {
                Text(Self.notSaved)
                    .font(.title2Regular)
                    .foregroundStyle(Color.actionDestructive)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("triggersNotSaved")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("triggerPicker")
        // VoiceOver says the line that appears, which a person who can't see it would otherwise miss.
        .onChange(of: selection.failed) {
            guard selection.failed else { return }
            AccessibilityNotification.Announcement(Self.notSaved).post()
        }
    }

    /// What the line under the toggles says when a save fails.
    private static let notSaved = "That wasn't saved. Try again."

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
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button(action: action) {
            HStack(spacing: padding) {
                // Decoration: the "selected" trait says it to VoiceOver.
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.title2Bold)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(isOn ? .title2Bold : .title2Regular)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(padding)
            .frame(maxWidth: .infinity, minHeight: buttonHeight)
            .foregroundStyle(isOn ? Color.selectedContent : Color.textPrimary)
            .background {
                if isOn {
                    shape.fill(Color.selectedFill)
                }
            }
            .overlay {
                shape.strokeBorder(isOn ? Color.selectedContent : Color.textSecondary, lineWidth: isOn ? 2 : 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(selection.isSaving)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("trigger")
    }

    private func nameField(_ naming: Naming) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return VStack(alignment: .leading, spacing: spacing) {
            TextField("Like a long drive", text: Binding { naming.text } set: { self.naming?.text = $0 })
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .padding(spacing)
                .frame(minHeight: buttonHeight)
                .overlay { shape.strokeBorder(Color.textSecondary, lineWidth: 2) }
                .submitLabel(.done)
                .focused($nameFocused)
                .onSubmit(addNamed)
                .accessibilityLabel("Name of what came before it")
                .accessibilityIdentifier("triggerName")
            if let problem = naming.problem {
                Text(problem.words)
                    .font(.title2Regular)
                    .foregroundStyle(Color.actionDestructive)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("triggerNameProblem")
            }
            outlined("Add it", label: "Add what you typed", color: .actionSecondary, action: addNamed)
                .disabled(selection.isSaving)
            outlined("Cancel", label: "Cancel", color: .textPrimary) { self.naming = nil }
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
            AccessibilityNotification.Announcement(error.words).post()
        }
    }

    // Outlined and full width, like Undo, so they read as lesser than the toggles above them.
    private func outlined(_ title: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button(action: action) {
            Text(title)
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .foregroundStyle(color)
                .overlay { shape.strokeBorder(color, lineWidth: 2) }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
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
