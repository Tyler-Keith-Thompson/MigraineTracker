import SwiftUI

// Rows of stacks rather than a lazy grid: each row is held to its tallest choice, so a name that
// wraps at a larger text size makes its row's buttons one height, as ChoiceButtonStyle asks.
/// Choices laid out a number to a row, each as wide as the others and each row as tall as its
/// tallest, the last row's choices as wide as the rest.
///
/// Each choice is usually a button in `ChoiceButtonStyle`, which takes the height its row gives it.
public struct ChoiceRows<Item: Hashable, Choice: View>: View {
    private let items: [Item]
    private let columns: Int
    private let spacing: CGFloat
    private let choice: (Item) -> Choice

    /// `items`, `columns` to a row with `spacing` between them, each drawn by `choice`.
    ///
    /// - Parameters:
    ///   - items: The choices, in reading order.
    ///   - columns: How many choices go in a row; fewer than 1 counts as 1.
    ///   - spacing: The gap between two choices, across and down.
    ///   - choice: Draws one choice.
    public init(_ items: [Item], columns: Int, spacing: CGFloat, @ViewBuilder choice: @escaping (Item) -> Choice) {
        self.items = items
        self.columns = max(columns, 1)
        self.spacing = spacing
        self.choice = choice
    }

    public var body: some View {
        VStack(spacing: spacing) {
            ForEach(Self.rows(count: items.count, columns: columns), id: \.lowerBound) { row in
                HStack(spacing: spacing) {
                    ForEach(items[row], id: \.self) { item in
                        choice(item)
                    }
                    // Empty places at the end of a short last row, so its choices keep the width.
                    ForEach(0 ..< (columns - row.count), id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The positions each row holds, `columns` to a row and fewer in the last.
    ///
    /// - Parameters:
    ///   - count: How many choices there are.
    ///   - columns: How many go in a row; fewer than 1 counts as 1.
    /// - Returns: Each row's range of positions, in order, together covering `0 ..< count`; none for
    ///   no choices.
    /// - Complexity: O(`count` / `columns`).
    nonisolated package static func rows(count: Int, columns: Int) -> [Range<Int>] {
        let width = max(columns, 1)
        return stride(from: 0, to: max(count, 0), by: width).map { start in
            start ..< min(start + width, count)
        }
    }
}
