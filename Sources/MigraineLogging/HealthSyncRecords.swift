/// The app's two records that every write to Apple Health goes by: the migraines not kept yet, which
/// it leaves alone, and the ones whose copy in Health still has to be removed, which it doesn't write
/// back.
public struct HealthSyncRecords: Sendable {
    /// The migraines not kept yet, `Container.unkeptMigraines`.
    public let unkept: UnkeptMigraines
    /// The migraines whose copy in Health still has to be removed, `Container.pendingHealthRemovals`.
    public let removals: PendingHealthRemovals

    /// Both records, as the caller resolved them.
    public init(unkept: UnkeptMigraines, removals: PendingHealthRemovals) {
        self.unkept = unkept
        self.removals = removals
    }
}
