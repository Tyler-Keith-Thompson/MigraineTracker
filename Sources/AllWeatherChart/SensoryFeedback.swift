import PressureTimelineModule
import SwiftUI

extension PressureMoment.Feedback {
    /// The platform haptic the feedback plays as: a selection tick, or a medium impact.
    package var sensoryFeedback: SensoryFeedback {
        switch self {
        case .selection: .selection
        case .impact: .impact(weight: .medium)
        }
    }
}
