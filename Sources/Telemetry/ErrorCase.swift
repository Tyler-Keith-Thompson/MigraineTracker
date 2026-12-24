/// The name an error, or another reason a stage failed, goes under in a span or a metric: its type
/// and case, never what it carries.
public enum ErrorCase {
    // Read by reflection, so a module's errors need no list of their own here. An enum case with a
    // payload names itself in its mirror's one child's label, which leaves the payload out; a case
    // without one is its own description unless the type writes its own, which might hold anything,
    // so that type goes by its name alone, as any error that isn't an enum does.
    /// The type and case of `reason`: "WeatherHistoryError.transportFailed" for an enum's case, with
    /// or without a payload, and the type's name alone, "TimeoutError", for anything else or an enum
    /// that describes itself.
    ///
    /// - Parameter reason: The error a stage failed with, or the value that says why it failed, such
    ///   as a sync's problem.
    /// - Returns: The reason's type and case, or its type alone.
    public static func name(of reason: Any) -> String {
        let typeName = String(describing: type(of: reason))
        let mirror = Mirror(reflecting: reason)
        guard mirror.displayStyle == .enum else {
            return typeName
        }
        if let label = mirror.children.first?.label {
            return "\(typeName).\(label)"
        }
        guard !(reason is any CustomStringConvertible), !(reason is any CustomDebugStringConvertible), !(reason is any TextOutputStreamable) else {
            return typeName
        }
        return "\(typeName).\(String(describing: reason))"
    }
}
