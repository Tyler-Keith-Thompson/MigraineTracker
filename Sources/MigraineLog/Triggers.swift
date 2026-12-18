import Foundation

// A struct of the listed triggers and one named other rather than a set of an enum with an
// `other(name:)` case: a sealed entry keeps one name, in a slot of fixed length, and a set could
// hold two names that no layout keeps.
/// What the person says came before an episode of pain: any of the triggers the app lists, and one
/// of their own, named; none unless they say.
public struct Triggers: Sendable, Hashable {
    /// The triggers from the app's list.
    public var common: Set<Trigger>
    /// A trigger of the person's own, under the name they gave it, or nil when they gave none.
    public var other: TriggerName?

    /// The triggers `common` lists, and the one named `other`; none unless given.
    ///
    /// - Parameters:
    ///   - common: The triggers from the app's list.
    ///   - other: A trigger of the person's own, or nil for none.
    public init(_ common: Set<Trigger> = [], other: TriggerName? = nil) {
        self.common = common
        self.other = other
    }

    /// Whether the person said nothing came before it.
    public var isEmpty: Bool {
        common.isEmpty && other == nil
    }

    /// These triggers with `trigger` taken out when they hold it, or put in when they don't.
    ///
    /// - Parameter trigger: The trigger to take out or put in.
    /// - Returns: The triggers after the change; ``other`` is left as it is.
    public func toggling(_ trigger: Trigger) -> Triggers {
        var toggled = self
        if toggled.common.remove(trigger) == nil {
            toggled.common.insert(trigger)
        }
        return toggled
    }
}
