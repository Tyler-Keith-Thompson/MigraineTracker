import SwiftUI

/// The style of a quiet action under a screen's main one, such as "Log another kind of pain": its
/// label alone, in `Color.front`, as wide as the screen and at least 44 points tall, so the whole
/// row is the target.
public struct TextButtonStyle: ButtonStyle {
    private let alignment: TextAlignment

    /// The style, its words centered or at one edge of the width.
    ///
    /// - Parameter alignment: Where the words stand across the width, and how their lines align.
    public init(alignment: TextAlignment = .center) {
        self.alignment = alignment
    }

    public func makeBody(configuration: Configuration) -> some View {
        TextButton(configuration: configuration, alignment: alignment)
    }
}

extension ButtonStyle where Self == TextButtonStyle {
    /// The style of a quiet action under a screen's main one, its words centered.
    public static var text: TextButtonStyle { TextButtonStyle() }

    /// The style of a quiet action in a row that reads down its leading edge, such as an entry of a
    /// list, its words at the leading edge.
    public static var leadingText: TextButtonStyle { TextButtonStyle(alignment: .leading) }
}

private struct TextButton: View {
    let configuration: ButtonStyleConfiguration
    let alignment: TextAlignment
    @ScaledMetric(relativeTo: .headline) private var minimumHeight: CGFloat = 44
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.bodyEmphasized)
            .multilineTextAlignment(alignment)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Color.front)
            .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: frameAlignment)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
    }

    private var frameAlignment: Alignment {
        switch alignment {
        case .leading: .leading
        case .trailing: .trailing
        case .center: .center
        }
    }
}
