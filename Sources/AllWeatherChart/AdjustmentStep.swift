import PressureTimelineModule
import SwiftUI

extension AccessibilityAdjustmentDirection {
    /// Steps a chart's selection through `scrub` a moment on for VoiceOver's swipe up, or back for its
    /// swipe down.
    package func step(_ scrub: (TimelineScrub.Action) -> Void) {
        switch self {
        case .increment: scrub(.step(1))
        case .decrement: scrub(.step(-1))
        @unknown default: break
        }
    }
}
