import Announcements
import DesignSystem
import Hunches
import MigraineLog
import SwiftUI

/// The form a hunch is written in, with large controls: which kinds it is about, then up to three
/// conditions, each a series, its level or its change over 3 to 24 hours, which way, and a threshold
/// typed or stepped by large − and + buttons in the person's units; then Save and Cancel. What won't
/// do is said in words under the conditions, and read out by VoiceOver.
///
/// What is written is the screen's (``HunchEditing``), so its tests read it as it changes.
struct HunchBuilder: View {
    /// Where the builder stands, the screen's.
    @Binding var editing: HunchEditing
    /// The units thresholds are typed and shown in.
    let units: InsightUnits
    /// Has VoiceOver say why what is written won't do.
    let announcements: AnnouncementService
    @ScaledSpacing(.betweenItems) private var spacing
    @ScaledSpacing(.betweenGroups) private var groupSpacing
    @ScaledSpacing(.betweenItems) private var choiceSpacing
    @ScaledSpacing(.withinItem) private var lineSpacing
    // The 44-point minimum target at least, growing with the text.
    @ScaledMinimum(44, relativeTo: .body) private var fieldHeight
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        // A card: the builder is one unit the person is working in, as History's open row is.
        if let draft = editing.draft {
            Card {
                VStack(alignment: .leading, spacing: groupSpacing) {
                    VStack(alignment: .leading, spacing: lineSpacing) {
                        Text(InsightsCopy.builderHeading(changing: draft.id != nil))
                            .font(.sectionHeading)
                            .foregroundStyle(Color.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text(InsightsCopy.about(draft.kinds))
                            .font(.bodyRegular)
                            .foregroundStyle(Color.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(draft.conditions.indices, id: \.self) { index in
                        conditionForm(index, of: draft)
                    }
                    VStack(alignment: .leading, spacing: spacing) {
                        if draft.canAddCondition {
                            Button(InsightsCopy.addCondition) {
                                let added = HunchDraft.Condition(starting: .temperature, measure: .twentyFourHourChange, units: units)
                                change { $0.conditions.append(added) }
                            }
                            .buttonStyle(.compact)
                            .accessibilityHint("All of a hunch's conditions hold at once.")
                            .accessibilityIdentifier("addCondition")
                        }
                        if case .editing(_, let problem?) = editing {
                            Text(InsightsCopy.problem(problem))
                                .font(.bodyRegular)
                                .foregroundStyle(Color.signal)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("hunchProblem")
                        }
                        Button(InsightsCopy.saveHunch) { save(draft) }
                            .buttonStyle(.primary)
                            .accessibilityHint("Keeps this hunch and counts it against your history.")
                            .accessibilityIdentifier("saveHunch")
                        Button(InsightsCopy.cancelHunch) { editing = .closed }
                            .buttonStyle(.text)
                            .accessibilityHint("Closes this without keeping it.")
                            .accessibilityIdentifier("cancelHunch")
                    }
                }
            }
            .disabled(isSaving)
            .accessibilityIdentifier("hunchBuilder")
        }
    }

    private var isSaving: Bool {
        if case .saving = editing { true } else { false }
    }

    /// The controls of the condition at `index` of `draft`.
    private func conditionForm(_ index: Int, of draft: HunchDraft) -> some View {
        let condition = draft.conditions[index]
        let place = index + 1
        return VStack(alignment: .leading, spacing: spacing) {
            conditionHeader(index, removable: draft.conditions.count > 1)
            label(InsightsCopy.seriesHeading)
            grid(HunchCondition.Series.allCases) { series in
                choice(InsightsCopy.seriesTitle(series), isSelected: condition.series == series, hint: InsightsCopy.seriesHint(series)) {
                    change { $0.conditions[index] = $0.conditions[index].picking(series, units: units) }
                }
                .accessibilityIdentifier("series\(place)-\(InsightsCopy.seriesTitle(series))")
            }
            label(InsightsCopy.measureHeading)
            grid(HunchCondition.Measure.allCases) { measure in
                choice(InsightsCopy.measureTitle(measure), isSelected: condition.measure == measure) {
                    change { $0.conditions[index] = $0.conditions[index].picking(measure, units: units) }
                }
                .accessibilityIdentifier("measure\(place)-\(InsightsCopy.measureTitle(measure))")
            }
            label(InsightsCopy.directionHeading)
            grid(HunchCondition.Direction.allCases) { direction in
                let title = InsightsCopy.directionTitle(direction, measure: condition.measure)
                choice(title, isSelected: condition.direction == direction) {
                    change { $0.conditions[index].direction = direction }
                }
                .accessibilityIdentifier("direction\(place)-\(title)")
            }
            thresholdRow(index, condition: condition)
        }
    }

    /// The heading of the condition at `index`, with Remove beside it when it is `removable`.
    private func conditionHeader(_ index: Int, removable: Bool) -> some View {
        let place = index + 1
        // One over the other where the controls stack, as side by side would break both words.
        let header = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return header {
            Text(InsightsCopy.conditionHeading(place))
                .font(.bodyRegular.weight(.semibold))
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if removable {
                Button(InsightsCopy.removeCondition) { change { $0.conditions.remove(at: index) } }
                    .font(.bodyRegular.weight(.semibold))
                    .foregroundStyle(Color.signal)
                    .frame(minWidth: fieldHeight, minHeight: fieldHeight)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Remove condition \(place)")
                    .accessibilityIdentifier("removeCondition\(place)")
            }
        }
    }

    /// The threshold of the condition at `index`: its field, its unit, and − and + either side, or under
    /// it where the controls stack.
    private func thresholdRow(_ index: Int, condition: HunchDraft.Condition) -> some View {
        let place = index + 1
        let field = thresholdField(index, condition: condition)
        let lower = Button("−") { change { $0.conditions[index] = $0.conditions[index].stepped(-1, units: units) } }
            .buttonStyle(.compact)
            .accessibilityLabel(InsightsCopy.lowerThreshold)
            .accessibilityHint("Lowers condition \(place)'s threshold by one step.")
            .accessibilityIdentifier("lower\(place)")
        let raise = Button("+") { change { $0.conditions[index] = $0.conditions[index].stepped(1, units: units) } }
            .buttonStyle(.compact)
            .accessibilityLabel(InsightsCopy.raiseThreshold)
            .accessibilityHint("Raises condition \(place)'s threshold by one step.")
            .accessibilityIdentifier("raise\(place)")
        return VStack(alignment: .leading, spacing: spacing) {
            label(InsightsCopy.thresholdHeading)
                .accessibilityHidden(true)
            if stacks {
                field
                // Each is as wide as it is tall at least, so both can be wider than the card.
                RowOrColumnLayout(spacing: spacing, spreads: false) {
                    lower
                    raise
                }
            } else {
                HStack(spacing: spacing) {
                    lower.frame(maxWidth: fieldHeight * 1.75)
                    field
                    raise.frame(maxWidth: fieldHeight * 1.75)
                }
            }
        }
    }

    /// The name of a group of choices, over it.
    private func label(_ words: String) -> some View {
        Text(words)
            .font(.bodyRegular)
            .foregroundStyle(Color.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Whether the controls stack one to a row: at the accessibility text sizes in a compact width,
    /// where two side by side would break their words.
    private var stacks: Bool {
        dynamicTypeSize.isAccessibilitySize && horizontalSizeClass != .regular
    }

    /// The field the threshold of the condition at `index` is typed in, with its unit after it, or under
    /// it where the controls stack.
    private func thresholdField(_ index: Int, condition: HunchDraft.Condition) -> some View {
        let place = index + 1
        let symbol = units.thresholdSymbol(series: condition.series, measure: condition.measure)
        let spokenUnit = units.spokenThresholdUnit(series: condition.series, measure: condition.measure)
        let shape = RoundedRectangle(cornerRadius: Radius.choice, style: .continuous)
        // Side by side at those sizes, the unit would leave room for only the number's first digit.
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: spacing))
        return layout {
            TextField(
                InsightsCopy.thresholdHeading,
                text: Binding(
                    get: { editing.draft?.conditions[safe: index]?.threshold ?? "" },
                    set: { typed in change { $0.conditions[index].threshold = typed } }
                ),
                prompt: Text(InsightsCopy.thresholdPrompt).font(.bodyRegular)
            )
            .font(.bodyEmphasized.monospacedDigit())
            .foregroundStyle(Color.ink)
            .keyboardType(.decimalPad)
            .accessibilityLabel(InsightsCopy.thresholdLabel(place, unit: spokenUnit))
            .accessibilityIdentifier("threshold\(place)")
            if !symbol.isEmpty {
                Text(symbol)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.inkMuted)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, spacing)
        .padding(.vertical, stacks ? lineSpacing : 0)
        .frame(maxWidth: .infinity, minHeight: fieldHeight)
        // Outside the frame, which would otherwise let the stack around it squeeze two lines to its least height.
        .fixedSize(horizontal: false, vertical: true)
        .background(shape.fill(Color.surface))
        .overlay { shape.strokeBorder(Color.inkMuted, lineWidth: 1) }
    }

    /// A choice for each of `items`, two to a row, or one where the controls stack.
    private func grid<Item: Hashable>(_ items: [Item], @ViewBuilder choice: @escaping (Item) -> some View) -> some View {
        ChoiceRows(items, columns: stacks ? 1 : 2, spacing: choiceSpacing, choice: choice)
    }

    /// A choice reading `title`, chosen or not, that runs `action` when picked; it says it is chosen
    /// to VoiceOver as well as by its look.
    private func choice(_ title: String, isSelected: Bool, hint: String = "", action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.choice(isSelected: isSelected))
            .accessibilityLabel(title)
            .accessibilityHint(hint)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Changes what is written by `edit`, clearing the problem said, while it is being written.
    private func change(_ edit: (inout HunchDraft) -> Void) {
        guard case .editing(var draft, _) = editing else { return }
        edit(&draft)
        editing = .editing(draft, problem: nil)
    }

    /// Keeps `draft` when it makes a hunch, or says why it doesn't.
    private func save(_ draft: HunchDraft) {
        do throws(HunchProblem) {
            editing = .saving(draft, try draft.hunch(units: units))
        } catch {
            editing = .editing(draft, problem: error)
            announcements.announce(InsightsCopy.problem(error))
        }
    }
}

extension Array {
    /// The element at `index`, or `nil` when there is none.
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
