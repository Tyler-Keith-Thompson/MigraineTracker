import CloudKit

extension RecordSyncError {
    /// What `error`, thrown by CloudKit, means to the sync.
    ///
    /// A partial failure means what the most telling of its items' errors means
    /// (``mostTelling(_:)``); a `CancellationError`, or CloudKit's own word for one, means
    /// ``cancelled``.
    package init(_ error: any Error) {
        if let error = error as? RecordSyncError {
            self = error
            return
        }
        if error is CancellationError {
            self = .cancelled
            return
        }
        guard let error = error as? CKError else {
            self = .failure
            return
        }
        switch error.code {
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            self = .networkFailure
        case .quotaExceeded:
            self = .quotaExceeded
        case .notAuthenticated:
            self = .notAuthenticated
        case .accountTemporarilyUnavailable:
            self = .accountTemporarilyUnavailable
        case .operationCancelled:
            self = .cancelled
        case .partialFailure:
            self = Self.mostTelling(Array((error.partialErrorsByItemID ?? [:]).values)) ?? .failure
        default:
            self = .failure
        }
    }

    // A batch fails every item when one fails, and CloudKit names the others' batchRequestFailed,
    // which says only that something else failed.
    /// What the first of `errors` that isn't another item's failure means, or the first's, or nil
    /// when there are none.
    package static func mostTelling(_ errors: [any Error]) -> RecordSyncError? {
        let cause = errors.first { ($0 as? CKError)?.code != .batchRequestFailed } ?? errors.first
        return cause.map { RecordSyncError($0) }
    }
}
