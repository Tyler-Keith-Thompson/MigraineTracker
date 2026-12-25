import DesignSystem
import MigraineLog
import PressureTimelineModule
import SwiftUI

// A sheet rather than steps in the screen: the person asked for it, so covering the chart costs
// nothing, and the system's wheels move a day, an hour and a minute each in one turn. Rejected: the
// day, hour and five-minute steppers the screen had before, and the compact picker, which opens a
// calendar and a clock in popovers of its own.
/// The sheet that says when an entry started: a wheel of the day, the hour and the minute, held to
/// the range it is given, with Save and Cancel. It moves the start of a migraine just added at a
/// moment, from the start of the charts' period to now (``BackdatedStart``), or of an entry in "Your
/// log", any time up to now; or it gives the start of a past migraine before it is added, as far back
/// as the person likes.
struct MigraineStartSheet: View {
    /// What Save does with the start.
    enum Purpose {
        /// Moves the start of a migraine already added.
        case change
        /// Adds a migraine that started then.
        case addition
    }

    /// The kind of pain whose start the wheel shows.
    let kind: PainKind
    /// What Save does with the start.
    let purpose: Purpose
    /// The starts allowed.
    let range: ClosedRange<Date>
    /// The start the wheel shows.
    @Binding var start: Date
    /// Whether the change is being saved, which turns both buttons off.
    let isSaving: Bool
    /// How the wheel writes the day and time, in the screen's locale, calendar and time zone.
    let dates: EntryDateStyles
    /// Keeps the start the wheel shows.
    let save: () -> Void
    /// Closes the sheet and leaves the start as it was.
    let cancel: () -> Void
    @ScaledSpacing(.betweenSections) private var sectionSpacing
    @ScaledSpacing(.betweenItems) private var itemSpacing

    // Spelled out, as the private spacings would make the memberwise one private.
    init(
        kind: PainKind,
        purpose: Purpose,
        range: ClosedRange<Date>,
        start: Binding<Date>,
        isSaving: Bool,
        dates: EntryDateStyles,
        save: @escaping () -> Void,
        cancel: @escaping () -> Void
    ) {
        self.kind = kind
        self.purpose = purpose
        self.range = range
        _start = start
        self.isSaving = isSaving
        self.dates = dates
        self.save = save
        self.cancel = cancel
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Text("When did it start?")
                    .font(.sectionHeading)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                DatePicker(
                    "\(kind.title) started",
                    selection: $start,
                    in: range,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .environment(\.locale, dates.locale)
                .environment(\.calendar, dates.calendar)
                .environment(\.timeZone, dates.timeZone)
                .accessibilityLabel("When the \(kind.name) started")
                .accessibilityIdentifier("migraineStartPicker")
                VStack(spacing: itemSpacing) {
                    Button(action: save) {
                        Text("Save")
                    }
                    .buttonStyle(.primary)
                    .disabled(isSaving)
                    .accessibilityLabel("Save")
                    .accessibilityHint(saveHint)
                    .accessibilityIdentifier("saveMigraineStart")
                    Button(action: cancel) {
                        Text("Cancel")
                    }
                    .buttonStyle(.text)
                    .disabled(isSaving)
                    .accessibilityLabel("Cancel")
                    .accessibilityHint("Closes this and keeps the time as it was")
                    .accessibilityIdentifier("cancelMigraineStart")
                }
            }
            .padding(Spacing.margin)
        }
        .background(Color.surface)
        .presentationDetents([.medium, .large])
        // Swiping it away cancels, but not while the change is being saved.
        .interactiveDismissDisabled(isSaving)
    }

    /// What VoiceOver says Save does.
    private var saveHint: String {
        switch purpose {
        case .change: "Changes when the \(kind.name) started to the time shown"
        case .addition: "Adds it, starting at the time shown"
        }
    }
}
