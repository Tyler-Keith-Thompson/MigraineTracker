import SwiftUI

// A word and a color together, never the color alone: the level is in the words ("High migraine
// risk"), the shape of the symbol differs by level, and the color only repeats them. Low is the
// app's own blue rather than a green, so a low risk reads as calm rather than as a reward; moderate
// is amber and high the signal red, each on a faint fill of its own color.
/// A risk's level as a badge: its symbol and its words, in the level's color on a faint fill of it,
/// in the emphasized body font, as tall as a line of it and a little more.
///
/// At the accessibility text sizes the symbol goes above the words, so the words keep the width,
/// and the words wrap inside the badge, which grows to hold them under a card's corners.
public struct RiskBadge: View {
    /// How strongly a badge speaks: the level of the risk it shows.
    public enum Tone: Sendable, Hashable {
        /// A low risk, in `Color.front`.
        case low
        /// A moderate risk, in `Color.amber`.
        case moderate
        /// A high risk, in `Color.signal`.
        case high
    }

    private let title: String
    private let symbolName: String
    private let tone: Tone
    @ScaledMetric(relativeTo: .headline) private var minimumHeight: CGFloat = 32
    @ScaledSpacing(.withinItem, relativeTo: .headline) private var verticalPadding
    @ScaledSpacing(.betweenItems, relativeTo: .headline) private var horizontalPadding
    @ScaledSpacing(.withinItem, relativeTo: .headline) private var symbolSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A badge that reads `title` beside the SF Symbol `symbolName`, in `tone`'s color.
    ///
    /// - Parameters:
    ///   - title: The level in words, naming it: "High migraine risk".
    ///   - symbolName: The SF Symbol drawn beside the words, which only decorates.
    ///   - tone: The level, which picks the color.
    public init(_ title: String, symbolName: String, tone: Tone) {
        self.title = title
        self.symbolName = symbolName
        self.tone = tone
    }

    public var body: some View {
        content
            .font(.bodyEmphasized)
            .foregroundStyle(tone.color)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(minHeight: minimumHeight)
            .fixedSize(horizontal: false, vertical: true)
            .background(shape.fill(tone.tint))
    }

    // A stack of each kind rather than one AnyLayout switched between them: the switched layout
    // reported the badge as tall as its minimum at the accessibility sizes, so the words it wrapped
    // spilled over the line below it.
    @ViewBuilder private var content: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: symbolSpacing) {
                symbol
                words
            }
        } else {
            HStack(spacing: symbolSpacing) {
                symbol
                words
            }
        }
    }

    private var symbol: some View {
        Image(systemName: symbolName)
            .accessibilityHidden(true)
    }

    private var words: some View {
        Text(title)
            .lineLimit(nil)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    // A capsule while the words fit on a line; once they wrap, a card's corners, as a capsule's
    // radius on a block several lines tall would round it into a lozenge.
    private var shape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: dynamicTypeSize.isAccessibilitySize ? Radius.card : minimumHeight / 2,
            style: dynamicTypeSize.isAccessibilitySize ? .continuous : .circular
        )
    }
}

extension RiskBadge.Tone {
    /// The color of the words and the symbol: `Color.front`, `Color.amber` or `Color.signal`.
    public var color: Color {
        switch self {
        case .low: .front
        case .moderate: .amber
        case .high: .signal
        }
    }

    /// The fill behind them.
    fileprivate var tint: Color {
        switch self {
        case .low: .frontTint
        case .moderate: .amberTint
        case .high: .signalTint
        }
    }
}
