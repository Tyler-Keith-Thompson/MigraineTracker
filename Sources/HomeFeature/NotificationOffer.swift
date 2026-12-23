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
    /// The person has answered, now or before, or dismissed the offer: it doesn't show.
    case answered
}
