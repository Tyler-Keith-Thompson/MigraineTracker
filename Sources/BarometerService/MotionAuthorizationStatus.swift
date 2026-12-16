/// Whether the person has let the app read motion data, as Core Motion's `CMAuthorizationStatus`
/// reports it.
package enum MotionAuthorizationStatus: Sendable, Hashable {
    /// The person hasn't been asked yet; starting updates asks them.
    case notDetermined
    /// A restriction on the device, such as parental controls, forbids access.
    case restricted
    /// The person refused access.
    case denied
    /// The person allowed access.
    case authorized
}
