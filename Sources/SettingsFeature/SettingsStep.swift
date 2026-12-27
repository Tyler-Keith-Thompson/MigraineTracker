import Announcements
import SwiftUI

// The step itself says it, rather than a flag beside it: a page also moves its steps by reading the
// access as it opens, and a sync pass by ending, and none of those is anything the person asked for.
/// Where one of the settings' sections stands while it waits on a service, which knows whether what the
/// wait ends in answers the person's tap.
protocol SettingsStep: Hashable, Sendable {
    /// Whether `next`, where this step's wait ended, answers the person's tap with words they would
    /// otherwise not hear, so VoiceOver says them.
    func announces(_ next: Self) -> Bool
}

extension View {
    /// Does what `step` waits on each time it changes, moves it on to where that ended, and has
    /// VoiceOver say the section's words for it when it answers the person's tap.
    ///
    /// A wait cancelled as the settings go away moves nothing and says nothing.
    ///
    /// - Parameters:
    ///   - step: The step, moved on as its work ends.
    ///   - announcements: Has VoiceOver say the words.
    ///   - outcome: Does the work of the step given, and returns the step after it, or nil when there
    ///     is nothing to do or it was cancelled.
    ///   - words: The words the section shows for a step, or nil when it shows none.
    /// - Returns: The view, with the task that does the work.
    func following<Step: SettingsStep>(
        _ step: Binding<Step>,
        announcements: AnnouncementService,
        outcome: @escaping @MainActor (Step) async -> Step?,
        words: @escaping @MainActor (Step) -> String?
    ) -> some View {
        let current = step.wrappedValue
        return task(id: current) {
            // The end of a wait moves only the step it was started for, never one a tap or a pass
            // moved it to meanwhile.
            guard let next = await outcome(current), step.wrappedValue == current else { return }
            step.wrappedValue = next
            if current.announces(next), let words = words(next) {
                announcements.announce(words)
            }
        }
    }
}
