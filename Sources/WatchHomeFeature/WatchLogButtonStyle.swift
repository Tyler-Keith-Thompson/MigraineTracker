import SwiftUI

// Its own style rather than the system's prominent one, which fades whenever the button is off: this
// one is off while it says what the tap did, and that has to be read at a glance.
/// The look of the watch's log button: full width, filled with the action blue under white words; or,
/// once it says what the tap on it did, a faint fill of the front blue under words in it, as clear
/// while the button is off. One style with two looks, so the button stays the same button, and
/// VoiceOver stays on it.
struct WatchLogButtonStyle: ButtonStyle {
    /// Whether the button says what the last tap did rather than offering one.
    let isConfirming: Bool
    // Well over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title3) private var minimumHeight: CGFloat = 52
    @Environment(\.isEnabled) private var isEnabled

    init(isConfirming: Bool) {
        self.isConfirming = isConfirming
    }

    func makeBody(configuration: Configuration) -> some View {
        // Half the least height rather than a capsule, whose ends would curve into words that wrap.
        let shape = RoundedRectangle(cornerRadius: minimumHeight / 2, style: .circular)
        configuration.label
            .font(.watchAction)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(isConfirming ? Color.watchFront : .white)
            .padding(.horizontal, WatchSpacing.betweenItems)
            .padding(.vertical, WatchSpacing.betweenItems)
            .frame(maxWidth: .infinity, minHeight: minimumHeight)
            .background(shape.fill(isConfirming ? Color.watchFront.opacity(0.18) : .watchAction))
            .contentShape(shape)
            .opacity(opacity(isPressed: configuration.isPressed))
    }

    private func opacity(isPressed: Bool) -> Double {
        if isConfirming { return 1 }
        if !isEnabled { return 0.45 }
        return isPressed ? 0.75 : 1
    }
}
