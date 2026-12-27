/// Where the offer to notify the person of a high risk stands.
enum NotificationOffer: Hashable {
    /// No risk has shown yet, so the permission hasn't been read.
    case unread
    /// A risk shows, and the permission is being read.
    case reading
    /// The person hasn't been asked: the offer shows.
    case offered
    /// The person tapped the offer and the system is asking them.
    case asking
    /// The person tapped the offer and allowed notifications: the screen says what comes of it until
    /// they leave.
    case allowed
    /// The person tapped the offer and refused, or had in the system's Settings: the screen says where
    /// to allow them, on the device its words call `deviceName`, until they leave.
    case refused(deviceName: String)
    /// The system couldn't ask: the offer still shows, with that under it.
    case failed
    /// The person answered before, or dismissed the offer: nothing shows.
    case answered

    /// Where the offer stands once the screen goes away: an answer said is put away, and one that
    /// failed is offered again.
    var afterLeaving: NotificationOffer {
        switch self {
        case .allowed, .refused: .answered
        case .failed: .offered
        case .unread, .reading, .offered, .asking, .answered: self
        }
    }

    /// What the screen and VoiceOver say of the person's answer, or nil while there is none to tell.
    var words: String? {
        switch self {
        case .allowed: "Headfront will ask how you are when your risk is high."
        case .refused(let deviceName):
            "Notifications are off for Headfront. Turn them on in your \(deviceName)'s Settings to be asked when your risk is high."
        case .failed: "That didn't work. Try again."
        case .unread, .reading, .offered, .asking, .answered: nil
        }
    }
}
