import SwiftUI

// Its own style rather than ChoiceButtonStyle: a choice fills its share of a row and wraps its words,
// where a chip is as wide as its words on one line, so a row of them scrolls sideways rather than
// wrapping on a narrow screen.
/// The style of one of a row of choices that scrolls sideways, such as a kind of pain or a chart: a
/// capsule as wide as its words on one line, growing with the text: while chosen, its words and a
/// thicker outline in `Color.front` on `Color.frontTint` (light enough that a kind's symbol in it
/// keeps its color); otherwise its words in `Color.ink` on a card's color, outlined by a hairline.
///
/// The view still says it is chosen to VoiceOver (`accessibilityAddTraits(.isSelected)`).
public struct ChipButtonStyle: ButtonStyle {
    /// Whether this chip is the one chosen.
    public let isSelected: Bool

    /// The style of a chip that is chosen, or not.
    ///
    /// - Parameter isSelected: Whether this chip is the one chosen.
    public init(isSelected: Bool) {
        self.isSelected = isSelected
    }

    public func makeBody(configuration: Configuration) -> some View {
        Chip(configuration: configuration, isSelected: isSelected)
    }
}

extension ButtonStyle where Self == ChipButtonStyle {
    /// The style of a chip that is chosen, or not.
    public static func chip(isSelected: Bool) -> ChipButtonStyle { ChipButtonStyle(isSelected: isSelected) }
}

private struct Chip: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    // Shorter than a button's 44 points to look like a chip; the target still reaches 44 (below).
    private let size = ChipSize()
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        // Circular corners of half the least height, as DesignSystem's capsule buttons draw them:
        // a Capsule's continuous ends drew stray flat edges beside the outline.
        let shape = RoundedRectangle(cornerRadius: size.minimumHeight / 2, style: .circular)
        configuration.label
            .font(.bodyRegular)
            // Its natural width on one line: the row scrolls rather than the words wrapping.
            .fixedSize()
            .foregroundStyle(isSelected ? Color.front : Color.ink)
            .padding(.horizontal, .cardInset)
            .frame(minHeight: size.minimumHeight)
            .background(shape.fill(isSelected ? Color.frontTint : Color.raised))
            .overlay(shape.strokeBorder(isSelected ? Color.front : Color.inkMuted.opacity(0.4), lineWidth: isSelected ? 2 : 1))
            .contentShape(ChipTarget(
                horizontalOverhang: size.horizontalOverhang,
                verticalOverhang: size.verticalOverhang,
                cornerRadius: size.minimumHeight / 2 + size.verticalOverhang
            ))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }
}

/// A chip's least height, and how far the area that answers a touch reaches past its capsule, scaled with
/// Dynamic Type; the two together are never under 44 points tall.
private struct ChipSize: DynamicProperty {
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 36
    @ScaledMetric(relativeTo: .body) private var overhang: CGFloat = 4

    /// The capsule's least height.
    var minimumHeight: CGFloat { height }
    /// How far the target reaches past the capsule at either side.
    var horizontalOverhang: CGFloat { overhang }
    /// How far the target reaches above the capsule, and below it.
    var verticalOverhang: CGFloat { max(overhang, (44 - height) / 2) }
}

// Taller than the capsule by more than it is wider: reaching as far to the sides at the smallest text
// sizes, it would take the touches meant for the next chip.
/// The area of a chip that answers a touch.
private struct ChipTarget: Shape {
    let horizontalOverhang: CGFloat
    let verticalOverhang: CGFloat
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let target = rect.insetBy(dx: -horizontalOverhang, dy: -verticalOverhang)
        return Path(roundedRect: target, cornerRadius: cornerRadius, style: .circular)
    }
}

/// Chips in one row that scrolls sideways when they are wider than the screen, so they never wrap.
public struct ChipRow<Content: View>: View {
    private let content: Content
    @ScaledSpacing(.betweenItems) private var spacing
    private let size = ChipSize()

    /// A row of the chips `content` builds.
    ///
    /// - Parameter content: The chips, each a button in ``ChipButtonStyle``.
    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: spacing) {
                content
            }
            // Room for the chips' targets, which reach past their capsules.
            .padding(.vertical, size.verticalOverhang)
        }
        .scrollIndicators(.hidden)
        // The row's chips scroll out to the screen's edges rather than stopping at the margin.
        .scrollClipDisabled()
    }
}
