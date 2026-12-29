import Foundation

/// One point of a line: when its bucket starts, and its value there.
package struct TimelinePoint: Equatable {
    package let time: Date
    package let value: Double
}
