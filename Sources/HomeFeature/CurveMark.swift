import Foundation

/// One of the curve's words and where it goes.
struct CurveMark: Equatable, Identifiable {
    /// Where a mark goes on the curve.
    enum Placement: Equatable {
        /// Over or under the point, centered on it or beside it.
        case at(PressureSparkline.Point, Edge, Side)
        /// At the bottom of the curve's leading edge.
        case start
    }

    /// Whether a mark is over its point or under it.
    enum Edge: Equatable {
        case above
        case below
    }

    /// Whether a mark is centered on its point, ends before it or starts after it.
    enum Side: Equatable {
        case centered
        case leading
        case trailing
    }

    /// The words: "Tue 3:42 PM", "Now", "Low 29.72 inHg at 3:42 AM".
    let text: String
    /// Where they go.
    let placement: Placement
    var id: String { text }
}
