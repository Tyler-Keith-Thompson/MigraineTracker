import SwiftUI

// Outlined rather than filled: a red fill would be the loudest thing on a calm screen, and the action
// it marks should be the one a person reaches for least.
/// The style of an action that removes something the person recorded: a capsule outlined in
/// `Color.signal` with its label in the same color, as wide as its words, at least 44 points tall and
/// growing with the text.
public struct DestructiveButtonStyle: ButtonStyle {
    /// The style.
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        CapsuleButton(configuration: configuration, look: .outlined(.signal), width: .fitted, minimumHeight: 44, relativeTo: .headline)
            .font(.bodyEmphasized)
    }
}

extension ButtonStyle where Self == DestructiveButtonStyle {
    /// The style of an action that removes something the person recorded.
    public static var destructive: DestructiveButtonStyle { DestructiveButtonStyle() }
}
