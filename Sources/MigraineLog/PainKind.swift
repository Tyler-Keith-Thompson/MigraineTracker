import Foundation

/// What kind of pain an entry in the log is: a migraine, unless the person says otherwise.
///
/// Migraines and headaches are the kinds Apple Health records, as headaches; the others stay in the
/// app.
public enum PainKind: Sendable, Hashable {
    /// A migraine.
    case migraine
    /// A headache that isn't a migraine.
    case headache
    /// Pain in the joints, and where, when the person said.
    case jointPain(JointLocation?)
    /// Back pain.
    case backPain
    /// A kind of pain the app has no name for, under the name the person gave it.
    case other(name: PainName)

    /// Whether Apple Health records this kind, as a headache: a migraine or a headache.
    public var isHeadache: Bool {
        self == .migraine || self == .headache
    }

}

/// Where in the body joint pain is.
public enum JointLocation: String, Sendable, Hashable, CaseIterable, Codable {
    /// The hands and fingers.
    case hands
    /// The knees.
    case knees
    /// The hips.
    case hips
    /// The joints of the back.
    case back
    /// Joints the other cases don't name.
    case other
}
