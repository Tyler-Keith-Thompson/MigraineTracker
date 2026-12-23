import SwiftUI

// As wide as its words rather than the screen: a screen's secondary actions (Undo, Notify me, Try
// again) are smaller than its one main action, so the main one is found at a glance. At least 44
// points tall, the least target Apple's guidelines give.
/// The style of a secondary action: a capsule outlined in `Color.front`, as wide as its words, its
/// label in the emphasized body font, at least 44 points tall and growing with the text.
public struct CompactButtonStyle: ButtonStyle {
    /// The style.
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        CapsuleButton(configuration: configuration, look: .outlined(.front), width: .fitted, minimumHeight: 44, relativeTo: .headline)
            .font(.bodyEmphasized)
    }
}

extension ButtonStyle where Self == CompactButtonStyle {
    /// The style of a secondary action.
    public static var compact: CompactButtonStyle { CompactButtonStyle() }
}
