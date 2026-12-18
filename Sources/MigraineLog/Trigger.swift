import Foundation

/// Something the person says came before an episode of pain, from the list the app offers.
///
/// A trigger the list doesn't hold goes in ``Triggers/other`` under the name the person gives it.
public enum Trigger: Sendable, Hashable, CaseIterable {
    /// Too little sleep, or sleep that didn't rest.
    case poorSleep
    /// Stress.
    case stress
    /// A drink of alcohol.
    case alcohol
    /// Caffeine, or going without the usual amount.
    case caffeine
    /// A meal skipped or put off.
    case skippedMeal
    /// A menstrual period.
    case period
    /// Bright light, or a long time at a screen.
    case brightLight
    /// A strong smell.
    case strongSmell
}
