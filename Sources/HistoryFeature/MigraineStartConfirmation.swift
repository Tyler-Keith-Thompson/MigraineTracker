import DesignSystem
import PressureTimelineModule
import SwiftUI

/// The panel that asks, under the readout, when a migraine added at a moment on the history's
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
    // The gaps and the buttons' height grow with the text; the padding stays fixed, since padding
    // that grew would squeeze the largest text sizes into a narrow column.
    private let padding: CGFloat = 16
    @ScaledMetric(relativeTo: .title) private var sectionSpacing: CGFloat = 24
    @ScaledMetric(relativeTo: .title) private var lineSpacing: CGFloat = 4
    @ScaledMetric(relativeTo: .title) private var cornerRadius: CGFloat = 16
    // Well over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title) private var buttonHeight: CGFloat = 60
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @AccessibilityFocusState private var startIsFocused: Bool

    // In the screen under the readout rather than a sheet, so the chart and the moment the person
    // picked stay in sight while they move the start.
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        VStack(alignment: .leading, spacing: sectionSpacing) {
            Text("Add a migraine")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            start
            // Buttons that step the start rather than a DatePicker: the system's wheels keep one
            // small size at every text size, and its compact control opens a calendar and a clock
            // in popovers; a large earlier and later button for each step grows with the text and
            // takes one tap.
            VStack(spacing: lineSpacing * 3) {
                ForEach(StartStep.allCases, id: \.self) { step in
                    stepRow(step)
                }
            }
            if let nearby {
                Text("You logged one at \(nearby.formatted(timeOfDay)). Add another?")
                    .font(.title2Bold)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("nearbyMigraine")
            }
            addButton
            cancelButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding)
        .overlay {
            shape.strokeBorder(Color.actionPrimary, lineWidth: 2)
        }
        // The panel appears where the person tapped, but VoiceOver stays on the button or the line
        // whose action opened it unless it is sent on.
        .onAppear { startIsFocused = true }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            Text("It started")
                .font(.title2Regular)
                .foregroundStyle(Color.textSecondary)
            Text(backdate.start.formatted(day))
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
            Text(backdate.start.formatted(timeOfDay))
                .font(.largeTitleBold)
                .foregroundStyle(Color.textPrimary)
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
            VStack(alignment: .leading, spacing: lineSpacing * 2) {
                stepName(step)
                HStack(spacing: lineSpacing * 3) {
                    stepButton(step, by: -1)
                    stepButton(step, by: 1)
                }
            }
        } else {
            HStack(spacing: lineSpacing * 3) {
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
            .font(.title2Bold)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
    }

    private func stepButton(_ step: StartStep, by direction: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        let atEnd = direction < 0 ? backdate.start <= backdate.range.lowerBound : backdate.start >= backdate.range.upperBound
        let color = atEnd ? Color.textSecondary : Color.actionSecondary
        return Button {
            self.step(step.component, direction * step.count)
        } label: {
            Image(systemName: direction < 0 ? "minus" : "plus")
                .font(.titleBold)
                .frame(minWidth: buttonHeight, maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: buttonHeight)
                .foregroundStyle(color)
                .overlay {
                    shape.strokeBorder(color, lineWidth: 2)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(atEnd)
        .accessibilityLabel("\(step.title) \(direction < 0 ? "earlier" : "later")")
        .accessibilityIdentifier("\(step.identifier)\(direction < 0 ? "Earlier" : "Later")")
    }

    // Filled, as the one thing the panel is for; Cancel is outlined under it.
    private var addButton: some View {
        Button(action: add) {
            Text("Add the migraine")
                .font(.titleBold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
        }
        // The prominent style draws its label in white, which the text color must not override.
        .buttonStyle(.borderedProminent)
        .tint(Color.actionPrimary)
        .disabled(isBusy)
        .accessibilityLabel("Add the migraine")
        .accessibilityHint("Logs a migraine starting at the time shown.")
        .accessibilityIdentifier("confirmAddedMigraine")
    }

    private var cancelButton: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button(action: cancel) {
            Text("Cancel")
                .font(.titleBold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .foregroundStyle(Color.actionSecondary)
                .overlay {
                    shape.strokeBorder(Color.actionSecondary, lineWidth: 2)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cancel")
        .accessibilityHint("Closes this without adding a migraine.")
        .accessibilityIdentifier("cancelAddedMigraine")
    }

    /// The day the migraine started on: "Tuesday, December 15, 2026".
    private var day: Date.FormatStyle {
        Date.FormatStyle(date: .complete, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
    }

    /// The time of day the migraine started at: "3:40 PM".
    private var timeOfDay: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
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
