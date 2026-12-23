import DesignSystem
import SwiftUI
import UsageAnalytics

// The switch rather than a second "stop" button beside the system's access: iOS gives an app no way
// to give up the access it was granted, so the switch stops the app reading, at once, and the words
// under it say where the access is removed for good. Behind a small link while the switch is on, as
// most people who leave it on needn't read them.
/// The controls a section shows once the person granted the access: the switch that lets the app use
/// the source, then `status` (where it stands, and any button of the section's own), then where to
/// remove the access for good, with a button that opens that place where it can be opened.
struct DataUseControls<Status: View>: View {
    /// The source the switch is for.
    let source: DataUseSwitched.Source
    /// Where the switch stands, and what its controls do.
    let use: DataUseSwitch
    /// Where the source's use stands, under the switch.
    @ViewBuilder let status: Status
    @ScaledSpacing(.betweenItems) private var rowSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            SwitchRow(title: source.title, isOn: use.isOn, identifier: source.identifier("UseSwitch"), action: use.flip)
            status
            if use.isOn && !use.showsRemoval.wrappedValue {
                removeAccessLink
            } else {
                removal
            }
        }
    }

    private var removeAccessLink: some View {
        Button { use.showsRemoval.wrappedValue = true } label: {
            Text("Remove access")
        }
        .buttonStyle(.leadingText)
        .accessibilityLabel("Remove access")
        .accessibilityHint("Shows how to remove Headfront's access for good.")
        .accessibilityIdentifier(source.identifier("RemoveAccess"))
    }

    @ViewBuilder private var removal: some View {
        InlineNote(source.removalWords)
            .leadingReadableWidth()
            .accessibilityIdentifier(source.identifier("Removal"))
        if use.opensRemoval {
            Button(action: use.openRemoval) {
                Text(source.removalButtonTitle)
            }
            .buttonStyle(.compact)
            .tint(Color.front)
            .accessibilityLabel(source.removalButtonTitle)
            .accessibilityHint(source.removalButtonHint)
            .accessibilityIdentifier(source.identifier("OpenRemoval"))
        }
    }
}
