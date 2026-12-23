import SwiftUI

// Words alone rather than DestructiveButtonStyle's outline: a list whose every row ends in an
// outlined capsule reads as a wall of warnings, and a removal is what a person reaches for least.
/// The style of an action that removes something, in a row of a list, such as Delete: its label
/// alone, in `Color.signal`, as wide as its words and at least 44 points square, growing with the
/// text.
public struct DestructiveTextButtonStyle: ButtonStyle {
    /// The style.
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        DestructiveTextButton(configuration: configuration)
    }
}

extension ButtonStyle where Self == DestructiveTextButtonStyle {
    /// The style of an action that removes something, in a row of a list.
    public static var destructiveText: DestructiveTextButtonStyle { DestructiveTextButtonStyle() }
}

private struct DestructiveTextButton: View {
    let configuration: ButtonStyleConfiguration
    @ScaledMetric(relativeTo: .headline) private var minimumSize: CGFloat = 44
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.bodyEmphasized)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Color.signal)
            .frame(minWidth: minimumSize, minHeight: minimumSize)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
    }
}
