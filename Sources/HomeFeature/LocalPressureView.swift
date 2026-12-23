import DesignSystem
import SwiftUI

// An element of its own for VoiceOver, apart from the large figure: two pressures in one sentence
// would be hard to tell apart by ear.
/// The line under the weather source's pressure that gives the phone barometer's: "Here, by your
/// phone's barometer: 24.91 inHg".
struct LocalPressureView: View {
    /// What the line says and speaks.
    let label: LocalPressureLabel

    var body: some View {
        Text(label.text)
            .font(.bodyRegular.monospacedDigit())
            .foregroundStyle(Color.inkMuted)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(label.accessibilityLabel)
            .accessibilityIdentifier("localPressure")
    }
}
