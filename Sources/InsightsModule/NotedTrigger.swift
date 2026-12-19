import MigraineLog

/// Something the person noted before an episode: one of the triggers the app lists, or one they
/// named.
public enum NotedTrigger: Hashable, Sendable {
    /// One of the triggers the app lists.
    case listed(Trigger)
    /// One the person named.
    case named(TriggerName)
}

/// How many of a kind's episodes the person noted something before.
public struct TriggerCount: Hashable, Sendable {
    /// What they noted.
    public let trigger: NotedTrigger
    /// The episodes they noted it before.
    public let episodes: Int

    /// A count as given.
    public init(trigger: NotedTrigger, episodes: Int) {
        self.trigger = trigger
        self.episodes = episodes
    }
}
