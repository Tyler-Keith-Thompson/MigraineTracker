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
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var fieldHeight: CGFloat = 56
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        if let draft = editing.draft {
            VStack(alignment: .leading, spacing: spacing) {
                Text(InsightsCopy.builderHeading(changing: draft.id != nil))
                    .font(.titleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(InsightsCopy.about(draft.kinds))
                    .font(.title2Regular)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(draft.conditions.indices, id: \.self) { index in
                    conditionForm(index, of: draft)
                }
                if draft.canAddCondition {
                    LargeButton(title: InsightsCopy.addCondition, hint: "All of a hunch's conditions hold at once.") {
                        change { $0.conditions.append(HunchDraft.Condition(starting: .temperature, measure: .twentyFourHourChange, units: units)) }
                    }
                    .accessibilityIdentifier("addCondition")
                }
                if case .editing(_, let problem?) = editing {
                    Text(InsightsCopy.problem(problem))
                        .font(.title2Regular)
                        .foregroundStyle(Color.actionDestructive)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("hunchProblem")
                }
                LargeButton(title: InsightsCopy.saveHunch, style: .primary, hint: "Keeps this hunch and counts it against your history.") {
                    save(draft)
                }
                .accessibilityIdentifier("saveHunch")
                LargeButton(title: InsightsCopy.cancelHunch, hint: "Closes this without keeping it.") { editing = .closed }
                    .accessibilityIdentifier("cancelHunch")
            }
            .disabled(isSaving)
            .frame(maxWidth: .infinity, alignment: .leading)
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
            grid {
                ForEach(HunchCondition.Series.allCases, id: \.self) { series in
                    ChoiceButton(
                        title: InsightsCopy.seriesTitle(series),
                        isSelected: condition.series == series,
                        hint: InsightsCopy.seriesHint(series)
                    ) {
                        change { $0.conditions[index] = $0.conditions[index].picking(series, units: units) }
                    }
                    .accessibilityIdentifier("series\(place)-\(InsightsCopy.seriesTitle(series))")
                }
            }
            label(InsightsCopy.measureHeading)
            grid {
                ForEach(HunchCondition.Measure.allCases, id: \.self) { measure in
                    ChoiceButton(title: InsightsCopy.measureTitle(measure), isSelected: condition.measure == measure) {
                        change { $0.conditions[index] = $0.conditions[index].picking(measure, units: units) }
                    }
                    .accessibilityIdentifier("measure\(place)-\(InsightsCopy.measureTitle(measure))")
                }
            }
            label(InsightsCopy.directionHeading)
            grid {
                ForEach(HunchCondition.Direction.allCases, id: \.self) { direction in
                    let title = InsightsCopy.directionTitle(direction, measure: condition.measure)
                    ChoiceButton(title: title, isSelected: condition.direction == direction) {
                        change { $0.conditions[index].direction = direction }
                    }
                    .accessibilityIdentifier("direction\(place)-\(title)")
                }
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
                .font(.title2Bold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if removable {
                Button(InsightsCopy.removeCondition) { change { $0.conditions.remove(at: index) } }
                    .font(.title2Bold)
                    .foregroundStyle(Color.actionDestructive)
                    .frame(minHeight: fieldHeight)
                    .accessibilityLabel("Remove condition \(place)")
                    .accessibilityIdentifier("removeCondition\(place)")
            }
        }
    }

    /// The threshold of the condition at `index`: its field, its unit, and − and + either side.
    private func thresholdRow(_ index: Int, condition: HunchDraft.Condition) -> some View {
        let place = index + 1
        let field = thresholdField(index, condition: condition)
        let lower = LargeButton(title: "−", spokenTitle: InsightsCopy.lowerThreshold, hint: "Lowers condition \(place)'s threshold by one step.") {
            change { $0.conditions[index] = $0.conditions[index].stepped(-1, units: units) }
        }
        .accessibilityIdentifier("lower\(place)")
        let raise = LargeButton(title: "+", spokenTitle: InsightsCopy.raiseThreshold, hint: "Raises condition \(place)'s threshold by one step.") {
            change { $0.conditions[index] = $0.conditions[index].stepped(1, units: units) }
        }
        .accessibilityIdentifier("raise\(place)")
        return VStack(alignment: .leading, spacing: spacing) {
            label(InsightsCopy.thresholdHeading)
                .accessibilityHidden(true)
            if stacks {
                field
                HStack(spacing: spacing) {
                    lower
                    raise
                }
            } else {
                HStack(spacing: spacing) {
                    lower.frame(maxWidth: fieldHeight * 1.5)
                    field
                    raise.frame(maxWidth: fieldHeight * 1.5)
                }
            }
        }
    }

    /// The name of a group of choices, over it.
    private func label(_ words: String) -> some View {
        Text(words)
            .font(.title2Regular)
            .foregroundStyle(Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Whether the controls stack one to a row: at the accessibility text sizes in a compact width,
    /// where two side by side would break their words.
    private var stacks: Bool {
        dynamicTypeSize.isAccessibilitySize && horizontalSizeClass != .regular
    }

    /// The field the threshold of the condition at `index` is typed in, with its unit after it.
    private func thresholdField(_ index: Int, condition: HunchDraft.Condition) -> some View {
        let place = index + 1
        let symbol = units.thresholdSymbol(series: condition.series, measure: condition.measure)
        let spokenUnit = units.spokenThresholdUnit(series: condition.series, measure: condition.measure)
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return HStack(spacing: spacing) {
            TextField(
                InsightsCopy.thresholdHeading,
                text: Binding(
                    get: { editing.draft?.conditions[safe: index]?.threshold ?? "" },
                    set: { typed in change { $0.conditions[index].threshold = typed } }
                ),
                prompt: Text(InsightsCopy.thresholdPrompt).font(.title2Regular)
            )
            .font(.title2Bold)
            .foregroundStyle(Color.textPrimary)
            .keyboardType(.decimalPad)
            .accessibilityLabel(InsightsCopy.thresholdLabel(place, unit: spokenUnit))
            .accessibilityIdentifier("threshold\(place)")
            if !symbol.isEmpty {
                Text(symbol)
                    .font(.title2Regular)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, spacing)
        .frame(maxWidth: .infinity, minHeight: fieldHeight)
        .overlay { shape.strokeBorder(Color.textSecondary, lineWidth: 2) }
    }

    /// Choices two to a row, or one where the controls stack.
    private func grid(@ViewBuilder _ content: () -> some View) -> some View {
        let columnCount = stacks ? 1 : 2
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columnCount), spacing: spacing) {
            content()
        }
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
            AccessibilityNotification.Announcement(InsightsCopy.problem(error)).post()
        }
    }
}

extension Array {
    /// The element at `index`, or `nil` when there is none.
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
