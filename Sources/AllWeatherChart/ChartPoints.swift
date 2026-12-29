import Foundation
import PressureTimelineModule
import PressureUnits

extension PressureTimeline {
    /// The line's runs as a chart draws them, each point's pressure in `unit`.
    package func chartPoints(in unit: PressureUnit) -> [[TimelinePoint]] {
        segments.map { $0.points.map { TimelinePoint(time: $0.time, value: $0.pressure.converted(to: unit.dimension).value) } }
    }
}

extension ConditionTimeline {
    /// The line's runs as a chart draws them.
    package var chartPoints: [[TimelinePoint]] {
        segments.map { $0.points.map { TimelinePoint(time: $0.time, value: $0.value) } }
    }
}
