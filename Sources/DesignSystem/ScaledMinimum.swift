import SwiftUI

// A @ScaledMetric alone shrinks under its value at the text sizes below the default, which would leave
// a 44-point target too small to hit. Rejected: max() at each use, which the next control would forget.
/// The least height or width of something tapped, scaled with Dynamic Type and never under 44 points,
/// the least a target may be:
/// `@ScaledMinimum(44, relativeTo: .headline) private var minimumHeight`.
@propertyWrapper
public struct ScaledMinimum: DynamicProperty {
    @ScaledMetric private var scaled: CGFloat

    /// The minimum `points`, scaled with Dynamic Type relative to `textStyle`.
    ///
    /// - Parameters:
    ///   - points: The minimum at the default text size.
    ///   - textStyle: The text style the minimum grows with.
    public init(_ points: CGFloat, relativeTo textStyle: Font.TextStyle) {
        _scaled = ScaledMetric(wrappedValue: points, relativeTo: textStyle)
    }

    /// The minimum in points at the current text size.
    public var wrappedValue: CGFloat { max(44, scaled) }
}
