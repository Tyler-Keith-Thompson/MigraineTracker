import SwiftUI

// A value the settings hand each section rather than the preference itself: the switch's state lives
// in SettingsView, which ViewInspector reads and the list's row follows, and the flip tracks the
// event through the screen's tracker.
/// Where the switch for one of the person's own sources of data stands, and what its controls do.
struct DataUseSwitch {
    /// Whether the person lets the app use the source.
    let isOn: Bool
    /// Whether the words on removing the access for good show while the switch is on; they always
    /// show while it is off.
    let showsRemoval: Binding<Bool>
    /// Whether the place the access is removed in can be opened from here.
    let opensRemoval: Bool
    /// Turns the switch the other way.
    let flip: () -> Void
    /// Opens the place the access is removed in.
    let openRemoval: () -> Void
}
