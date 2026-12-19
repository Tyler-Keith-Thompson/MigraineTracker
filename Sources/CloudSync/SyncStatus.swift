/// Where syncing with the person's other devices stands, after the last pass.
public enum SyncStatus: Sendable, Hashable {
    /// The person turned it off.
    case off
    /// On, and waiting for this device to hold the data key the person's devices share.
    case waitingForKey
    /// On, and the last pass reached iCloud.
    case syncing
    /// On, and no iCloud account is signed in.
    case noAccount
    /// On, and the last pass couldn't sync, for `problem`; the next tries again.
    case notSyncing(SyncProblem)
}

/// Why a pass couldn't sync.
public enum SyncProblem: Sendable, Hashable {
    /// The person's iCloud storage is full.
    case iCloudFull
    /// iCloud couldn't be reached.
    case offline
    /// The device is signed in to another iCloud account than the one it synced with: its records
    /// aren't merged into that account's until the person turns sync off and on.
    case otherAccount
    /// A restriction on the device, such as Screen Time, keeps the app from iCloud.
    case restricted
    /// iCloud can't be used from this device for now, or something else went wrong.
    case unavailable
}
