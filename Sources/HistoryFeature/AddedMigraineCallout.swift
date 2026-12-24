import DesignSystem
import MigraineLog
import MigraineLogging
import SwiftUI

// Where the moment's callout was, over the chart, rather than in the screen's column under it: the
// person's eyes are on the callout whose button they tapped, and a card under the chart could sit
// below the screen's edge, which left them thinking a tap had done nothing. Rejected: a panel under
// the chart that asked when it started before adding (two Add buttons, the real one off screen) and a
// sheet before adding (a second tap for the common case, a migraine at the moment picked).
/// What the history screen says over its chart once a migraine is added at a moment: "Migraine added
/// at 3:00 PM", a migraine already logged within an hour of it ("You logged one at 3:10 PM."), Undo
/// for ten seconds, Change time, which opens a sheet to move the start, and × to put it away; or that
/// the migraine wasn't saved, or that Undo removed it or couldn't.
///
/// Its buttons are elements of their own for VoiceOver, Voice Control and Full Keyboard Access; its
/// words read as one element.
struct AddedMigraineCallout: View {
    /// What the callout says: the migraine added at a time, or what became of it.
    let words: String
    /// When a migraine of the same kind already logged within an hour of the start started, written
    /// as a time of day, or nil when none was.
    let nearby: String?
    /// Takes the migraine back, or nil while Undo isn't offered.
    let undo: (() -> Void)?
    /// Opens the sheet that moves the start, or nil while the start can't be changed.
    let changeTime: (() -> Void)?
    /// Whether a save or a removal is under way, which turns Undo and Change time off.
    let isBusy: Bool
    /// What the screen says when a change of time didn't save, or nil.
    let changeFailure: String?
    /// Puts the callout away.
    let close: () -> Void
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Spelled out, as the private spacings would make the memberwise one private.
    init(
        words: String,
        nearby: String?,
        undo: (() -> Void)?,
        changeTime: (() -> Void)?,
        isBusy: Bool,
        changeFailure: String?,
        close: @escaping () -> Void
    ) {
        self.words = words
        self.nearby = nearby
        self.undo = undo
        self.changeTime = changeTime
        self.isBusy = isBusy
        self.changeFailure = changeFailure
        self.close = close
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.choice, style: .continuous)
        VStack(alignment: .leading, spacing: rowSpacing) {
            // × beside the words while they leave it room, over them at the accessibility sizes,
            // where a column beside them would break their words mid-word.
            if dynamicTypeSize.isAccessibilitySize {
                closeButton
                    .frame(maxWidth: .infinity, alignment: .trailing)
                wordsBlock
            } else {
                HStack(alignment: .top, spacing: lineSpacing) {
                    wordsBlock
                    closeButton
                }
            }
            if undo != nil || changeTime != nil {
                // On one line while they fit, one over the other where they don't.
                RowOrColumnLayout(spacing: rowSpacing, columnSpacing: rowSpacing) {
                    if let undo {
                        UndoButton(action: undo)
                            .disabled(isBusy)
                    }
                    if let changeTime {
                        Button(action: changeTime) {
                            Text("Change time")
                        }
                        .buttonStyle(.compact)
                        .disabled(isBusy)
                        .accessibilityLabel("Change time")
                        .accessibilityHint("Opens a picker to change when it started")
                        .accessibilityIdentifier("changeAddedMigraineTime")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.betweenItems)
        .background(shape.fill(Color.raised))
        // A hairline in both modes, as the moment's callout has: it floats over the chart's gridlines
        // and fill, which the raised color alone doesn't part it from in light mode.
        .overlay { shape.strokeBorder(Color.hairline, lineWidth: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("addedMigraineCallout")
    }

    private var wordsBlock: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            Text(words)
                .font(.bodyEmphasized)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("addedMigraine")
            if let nearby {
                Text(nearby)
                    .font(.footnoteRegular)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("nearbyMigraine")
            }
            if let changeFailure {
                Text(changeFailure)
                    .font(.footnoteRegular)
                    .foregroundStyle(Color.signal)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("startChangeFailure")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
        }
        .buttonStyle(.icon)
        .accessibilityLabel("Close")
        .accessibilityHint("Puts this away; the migraine stays added")
        .accessibilityIdentifier("closeAddedMigraine")
    }
}

extension MigraineLogState {
    /// What the history screen says about a migraine added in this state, its start written with
    /// `dates` as a time of day, and its day too unless it is `now`'s, or nil when it says nothing:
    /// "Migraine added at 3:00 PM", "Migraine added at 3:00 PM on Dec 14".
    func additionWords(_ dates: EntryDateStyles, now: Date) -> String? {
        switch self {
        case .ready, .saving:
            nil
        case .logged(let entry), .kept(let entry), .removing(let entry):
            "\(entry.kind.title) added at \(dates.startWords(entry.start, now: now))"
        case .failed(let entry):
            "That \(entry.kind.name) wasn't saved. Try again."
        case .removed(let entry):
            "\(entry.kind.title) removed"
        case .notRemoved(let entry):
            "That \(entry.kind.name) wasn't removed. You can delete it in your log."
        }
    }
}

extension EntryDateStyles {
    /// When a migraine added started, as the callout says it: "3:00 PM" on `now`'s day, "3:00 PM on
    /// Dec 14" on another.
    func startWords(_ start: Date, now: Date) -> String {
        let time = start.formatted(timeOfDay)
        var calendar = calendar
        calendar.timeZone = timeZone
        return calendar.isDate(start, inSameDayAs: now) ? time : "\(time) on \(start.formatted(monthAndDay))"
    }
}
