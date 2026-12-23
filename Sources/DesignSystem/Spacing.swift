import SwiftUI

// Named for what a gap parts rather than its size, so a screen says why two things stand apart and
// the same relationship looks the same everywhere: the lines of one item, the items of a group, the
// groups of a section, the sections of a screen. A stack owns the gaps between its children, and a
// child adds no padding outside itself.
// Each scales with Dynamic Type through ScaledSpacing (a gap that stays put while the text grows makes
// the largest sizes read as one block), except the margin: a margin that grew with the text would
// squeeze the largest sizes into a narrow column.
// Rejected: an environment value of scaled steps (every view would read it and multiply), and a
// stack type of the project's own (every container, Grid and Layout included, would need one).
/// A gap a screen is laid out with, named by what it parts.
public struct Spacing: Sendable, Hashable {
    /// The gap at the default text size, in points.
    public let points: CGFloat
    /// Whether the gap grows with Dynamic Type.
    public let scales: Bool

    private init(points: CGFloat, scales: Bool = true) {
        self.points = points
        self.scales = scales
    }

    /// 4 points: between the parts of one item, such as a figure and its note, or a symbol and its
    /// words.
    public static let withinItem = Spacing(points: 4)
    /// 10 points: between the items of one group, such as the lines of a list or a row's words and
    /// its button.
    public static let betweenItems = Spacing(points: 10)
    /// 16 points: between the groups of one section.
    public static let betweenGroups = Spacing(points: 16)
    /// 32 points: between a screen's sections.
    public static let betweenSections = Spacing(points: 32)
    /// 16 points: inside a card, between its edge and what it holds.
    public static let cardInset = Spacing(points: 16)
    /// 20 points: a screen's side margins, the one column's edges. Fixed whatever the text size.
    public static let margin = Spacing(points: 20, scales: false)
}

/// A gap from ``Spacing``, scaled with Dynamic Type as body text is (the margin excepted), for a stack's
/// `spacing:` or a padding: `@ScaledSpacing(.betweenItems) private var itemSpacing`.
@propertyWrapper
public struct ScaledSpacing: DynamicProperty {
    private let spacing: Spacing
    @ScaledMetric private var scaled: CGFloat

    /// The gap `spacing`, scaled with Dynamic Type relative to `textStyle`.
    ///
    /// - Parameters:
    ///   - spacing: The gap at the default text size.
    ///   - textStyle: The text style the gap grows with; body unless the gap parts larger text.
    public init(_ spacing: Spacing, relativeTo textStyle: Font.TextStyle = .body) {
        self.spacing = spacing
        _scaled = ScaledMetric(wrappedValue: spacing.points, relativeTo: textStyle)
    }

    /// The gap in points at the current text size.
    public var wrappedValue: CGFloat {
        spacing.scales ? scaled : spacing.points
    }
}

extension View {
    /// Pads `edges` by `spacing`, scaled with Dynamic Type as ``ScaledSpacing`` is.
    ///
    /// - Parameters:
    ///   - edges: The edges to pad.
    ///   - spacing: The gap.
    /// - Returns: The view, padded.
    public func padding(_ edges: Edge.Set, _ spacing: Spacing) -> some View {
        modifier(SpacingPadding(edges: edges, spacing: ScaledSpacing(spacing)))
    }

    /// Pads every edge by `spacing`, scaled with Dynamic Type as ``ScaledSpacing`` is.
    ///
    /// - Parameter spacing: The gap.
    /// - Returns: The view, padded.
    public func padding(_ spacing: Spacing) -> some View {
        padding(.all, spacing)
    }
}

private struct SpacingPadding: ViewModifier {
    let edges: Edge.Set
    let spacing: ScaledSpacing

    func body(content: Content) -> some View {
        content.padding(edges, spacing.wrappedValue)
    }
}

/// The corner radii a screen's shapes take, in points.
public enum Radius {
    /// 20 points: a card.
    public static let card: CGFloat = 20
    /// 12 points: a choice, a text field.
    public static let choice: CGFloat = 12
}
