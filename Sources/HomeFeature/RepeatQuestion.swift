import MigraineLog
import SwiftUI

/// The question before the home screen logs a kind of pain that probably repeats an entry the log
/// holds: "You logged a migraine at 3:44 PM. Log another?", with "Log another" and "Cancel".
///
/// It goes on the button that logs, so where the dialog is a popover it points at it, and VoiceOver
/// is back on that button once the question is answered.
struct RepeatQuestion: ViewModifier {
    /// The entry a tap probably repeats, while the question shows. Written as the dialog goes without
    /// being read, for HistoryLog's reason: a dismissal can come after the button's action.
    @Binding var entry: MigraineEntry?
    /// How the screen writes a time of day, in its locale, calendar and time zone.
    let timeOfDay: Date.FormatStyle
    /// Logs another of the kind.
    let logAnother: (PainKind) -> Void
    @AccessibilityFocusState private var isFocused: Bool

    // Spelled out, as the private focus would make the memberwise one private.
    init(entry: Binding<MigraineEntry?>, timeOfDay: Date.FormatStyle, logAnother: @escaping (PainKind) -> Void) {
        _entry = entry
        self.timeOfDay = timeOfDay
        self.logAnother = logAnother
    }

    func body(content: Content) -> some View {
        content
            .accessibilityFocused($isFocused)
            .confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible, presenting: entry) { entry in
                Button("Log another") {
                    self.entry = nil
                    isFocused = true
                    logAnother(entry.kind)
                }
                Button("Cancel", role: .cancel) {
                    self.entry = nil
                    isFocused = true
                }
            }
    }

    private var title: String {
        entry.map { "You logged \($0.kind.nounPhrase) at \($0.start.formatted(timeOfDay)). Log another?" } ?? ""
    }

    private var isPresented: Binding<Bool> {
        Binding {
            entry != nil
        } set: { isPresented in
            if !isPresented {
                entry = nil
            }
        }
    }
}
