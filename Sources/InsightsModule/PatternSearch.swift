/// Where the search for one kind's patterns stands: waiting for more episodes, or done.
public enum PatternSearch: Hashable, Sendable {
    /// Too few episodes can be compared with ordinary days to look: where they stand.
    case needsMoreEpisodes(EpisodeCounts)
    /// Every event with data was checked: how many, and the patterns that stood out, strongest first.
    case checked(count: Int, patterns: [Pattern])
}
