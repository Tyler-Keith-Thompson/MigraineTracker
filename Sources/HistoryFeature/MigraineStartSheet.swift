import DesignSystem
import MigraineLog
import PressureTimelineModule
import SwiftUI

// A sheet rather than steps in the screen: the person asked for it, so covering the chart costs
// nothing, and the system's wheels move a day, an hour and a minute each in one turn. Rejected: the
// day, hour and five-minute steppers the screen had before, and the compact picker, which opens a
// calendar and a clock in popovers of its own.
/// The sheet that moves when an entry started: a wheel of the day, the hour and the minute, held to
/// the range it is given, with Save and Cancel. For a migraine just added at a moment, that is from
/// the start of the charts' period to now (``BackdatedStart``); for an entry in "Your log", any time
/// up to now.
struct MigraineStartSheet: View {
    /// The migraine whose start moves.
    let entry: MigraineEntry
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
        entry: MigraineEntry,
        range: ClosedRange<Date>,
        start: Binding<Date>,
        isSaving: Bool,
        dates: EntryDateStyles,
        save: @escaping () -> Void,
        cancel: @escaping () -> Void
    ) {
        self.entry = entry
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
                    "\(entry.kind.title) started",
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
                .accessibilityLabel("When the \(entry.kind.name) started")
                .accessibilityIdentifier("migraineStartPicker")
                VStack(spacing: itemSpacing) {
                    Button(action: save) {
                        Text("Save")
                    }
                    .buttonStyle(.primary)
                    .disabled(isSaving)
                    .accessibilityLabel("Save")
                    .accessibilityHint("Changes when the \(entry.kind.name) started to the time shown")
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
}
