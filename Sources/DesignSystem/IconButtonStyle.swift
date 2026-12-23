import SwiftUI

/// The style of an action drawn as a symbol alone, such as a close button: the symbol in
/// `Color.inkMuted`, at least 44 points square, growing with the text. Give the button an
/// `accessibilityLabel`, as the symbol says nothing to VoiceOver.
public struct IconButtonStyle: ButtonStyle {
    /// The style.
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        IconButton(configuration: configuration)
    }
}

extension ButtonStyle where Self == IconButtonStyle {
    /// The style of an action drawn as a symbol alone.
    public static var icon: IconButtonStyle { IconButtonStyle() }
}

private struct IconButton: View {
    let configuration: ButtonStyleConfiguration
    @ScaledMetric(relativeTo: .body) private var minimumSize: CGFloat = 44
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.bodyEmphasized)
            .foregroundStyle(Color.inkMuted)
            .frame(minWidth: minimumSize, minHeight: minimumSize)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
    }
}
