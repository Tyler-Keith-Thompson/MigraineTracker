import SwiftUI

// DesignSystem's ScaledMinimum, copied: that module builds for iOS alone (Fonts.swift). A few lines
// duplicated cost less than a watch build of it for now.
/// The least height or width of something tapped, scaled with Dynamic Type and never under 44 points,
/// the least a target may be:
/// `@WatchScaledMinimum(44, relativeTo: .headline) private var minimumHeight`.
@propertyWrapper
struct WatchScaledMinimum: DynamicProperty {
    @ScaledMetric private var scaled: CGFloat

    /// The minimum `points`, scaled with Dynamic Type relative to `textStyle`.
    ///
    /// - Parameters:
    ///   - points: The minimum at the default text size.
    ///   - textStyle: The text style the minimum grows with.
    init(_ points: CGFloat, relativeTo textStyle: Font.TextStyle) {
        _scaled = ScaledMetric(wrappedValue: points, relativeTo: textStyle)
    }

    /// The minimum in points at the current text size.
    var wrappedValue: CGFloat { max(44, scaled) }
}
