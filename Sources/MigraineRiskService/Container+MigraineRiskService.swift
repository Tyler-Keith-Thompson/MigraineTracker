import DependencyInjection

extension Container {
    // Cached: the queue keeps every risk in order and the subject reaches every subscriber, which
    // two services would split.
    /// The risk of each kind of pain that the home screen shows, the watch's report carries (the
    /// main kind's), and the notifications tell of.
    public static let migraineRiskService = Factory(scope: .cached) { _MigraineRiskService() as MigraineRiskService }
}
