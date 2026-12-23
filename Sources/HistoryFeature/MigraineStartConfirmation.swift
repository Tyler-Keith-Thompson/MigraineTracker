import DesignSystem
import PressureTimelineModule
import SwiftUI

/// The panel that asks, under the callout, when a migraine added at a moment on the history's
/// charts started: the day and the time in large type, buttons that move it a day, an hour or five
/// minutes earlier or later, and buttons that add it or don't.
///
/// The start moves from the start of the charts' period to now and no further (``BackdatedStart``);
/// a step past either end stops there, and the buttons towards an end it stands at are off.
/// When a migraine is already logged within an hour of the start, the panel says when, and still
/// adds this one if asked. VoiceOver goes to the start as the panel appears.
struct MigraineStartConfirmation: View {
    /// The start chosen and the range it can be moved in.
    let backdate: BackdatedStart
    /// When the migraine logged within an hour of the start started, or nil when none was.
    let nearby: Date?
    // Given by the screen rather than read from the environment here: ViewInspector builds a child
    // view outside SwiftUI, where an @Environment property holds the host's value only when the
    // library's byte-pattern injection finds exactly one match in the struct's bytes; when it
    // doesn't, the property reads the simulator's locale and time zone.
    /// How the day and the time are written, in the screen's locale, calendar and time zone.
    let dates: EntryDateStyles
    /// Whether a migraine is being saved or removed, which turns the Add button off.
    let isBusy: Bool
    // A step rather than the date it reaches, so the screen steps from the start it holds when the
    // tap lands, never from one a quick second tap's panel hadn't drawn yet.
    /// Moves the start by a number of a calendar component: earlier when negative, later when
    /// positive.
    let step: (Calendar.Component, Int) -> Void
    /// Adds the migraine at the start.
    let add: () -> Void
    /// Closes the panel without adding it.
    let cancel: () -> Void
    // The gaps grow with the text; the card's padding stays fixed (Card).
    @ScaledSpacing(.betweenSections) private var sectionSpacing
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var stepSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var startIsFocused: Bool

    // In the screen under the callout rather than a sheet, so the chart and the moment the person
    // picked stay in sight while they move the start.
    // A card, as Home's panel for another kind is: one question, apart from the charts around it.
    var body: some View {
        Card {
            content
        }
        // The panel appears where the person tapped, but VoiceOver stays on the button or the line
        // whose action opened it unless it is sent on.
        .onAppear { startIsFocused = true }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: sectionSpacing) {
            Text("Add a migraine")
                .font(.sectionHeading)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            start
            // Buttons that step the start rather than a DatePicker: the system's wheels keep one
            // small size at every text size, and its compact control opens a calendar and a clock
            // in popovers; a large earlier and later button for each step grows with the text and
            // takes one tap.
            VStack(spacing: stepSpacing) {
                ForEach(StartStep.allCases, id: \.self) { step in
                    stepRow(step)
                }
            }
            if let nearby {
                Text("You logged one at \(nearby.formatted(dates.timeOfDay)). Add another?")
                    .font(.bodyEmphasized)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("nearbyMigraine")
                    // A sentence, held to the width a line reads well at while the card and its
                    // buttons span the screen's.
                    .leadingReadableWidth()
            }
            VStack(spacing: stepSpacing) {
                addButton
                cancelButton
            }
        }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            Text("It started")
                .font(.bodyRegular)
                .foregroundStyle(Color.inkMuted)
            Text(backdate.start.formatted(dates.day))
                .font(.sectionHeading)
                .foregroundStyle(Color.ink)
            Text(backdate.start.formatted(dates.timeOfDay))
                .font(.screenTitle)
                .foregroundStyle(Color.ink)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("migraineStartWords")
        .accessibilityFocused($startIsFocused)
    }

    // Minus and plus at either end of the step's name, so a row reads "earlier, a day, later"; at
    // the accessibility sizes the name has no room between them, so it stands over both.
    @ViewBuilder private func stepRow(_ step: StartStep) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: lineSpacing) {
                stepName(step)
                HStack(spacing: stepSpacing) {
                    stepButton(step, by: -1)
                    stepButton(step, by: 1)
                }
            }
        } else {
            HStack(spacing: stepSpacing) {
                stepButton(step, by: -1)
                stepName(step)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                stepButton(step, by: 1)
            }
        }
    }

    // VoiceOver reads the step in each button's label, so the name alone would say it twice.
    private func stepName(_ step: StartStep) -> some View {
        Text(step.title)
            .font(.bodyEmphasized)
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
    }

    // Outlined, each a third of the row with the step's name between, so the two directions are
    // large targets; faded and off at the end of the range the start can move in.
    private func stepButton(_ step: StartStep, by direction: Int) -> some View {
        let atEnd = direction < 0 ? backdate.start <= backdate.range.lowerBound : backdate.start >= backdate.range.upperBound
        return Button {
            self.step(step.component, direction * step.count)
        } label: {
            Image(systemName: direction < 0 ? "minus" : "plus")
        }
        .buttonStyle(.compact)
        .disabled(atEnd)
        .accessibilityLabel("\(step.title) \(direction < 0 ? "earlier" : "later")")
        .accessibilityIdentifier("\(step.identifier)\(direction < 0 ? "Earlier" : "Later")")
    }

    // Filled, as the one thing the panel is for; Cancel is the words alone under it.
    private var addButton: some View {
        Button(action: add) {
            Text("Add the migraine")
        }
        .buttonStyle(.primary)
        .disabled(isBusy)
        .accessibilityLabel("Add the migraine")
        .accessibilityHint("Logs a migraine starting at the time shown.")
        .accessibilityIdentifier("confirmAddedMigraine")
    }

    private var cancelButton: some View {
        Button(action: cancel) {
            Text("Cancel")
        }
        .buttonStyle(.text)
        .accessibilityLabel("Cancel")
        .accessibilityHint("Closes this without adding a migraine.")
        .accessibilityIdentifier("cancelAddedMigraine")
    }
}

/// How far a button in the panel moves the start: a day, an hour or five minutes, by the calendar.
private enum StartStep: CaseIterable {
    case day
    case hour
    case fiveMinutes

    /// The step as the row names it: "1 day", "1 hour", "5 minutes".
    var title: String {
        switch self {
        case .day: "1 day"
        case .hour: "1 hour"
        case .fiveMinutes: "5 minutes"
        }
    }

    /// The calendar component the step counts.
    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .hour: .hour
        case .fiveMinutes: .minute
        }
    }

    /// How many of ``component`` one step is.
    var count: Int {
        switch self {
        case .day, .hour: 1
        case .fiveMinutes: 5
        }
    }

    /// The start of the buttons' accessibility identifiers: "day", "hour", "fiveMinutes".
    var identifier: String {
        switch self {
        case .day: "day"
        case .hour: "hour"
        case .fiveMinutes: "fiveMinutes"
        }
    }
}
