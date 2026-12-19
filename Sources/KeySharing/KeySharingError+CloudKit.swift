import CloudKit

extension KeySharingError {
    /// What `error`, thrown by CloudKit, means to a pass of key sharing.
    ///
    /// A partial failure means what the most telling of its items' errors means
    /// (``mostTelling(_:)``); a `CancellationError`, or CloudKit's own word for one, means
    /// ``cancelled``.
    package init(_ error: any Error) {
        if let error = error as? KeySharingError {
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
        case .notAuthenticated, .accountTemporarilyUnavailable:
            self = .notAuthenticated
        case .zoneNotFound, .userDeletedZone:
            self = .zoneMissing
        case .operationCancelled:
            self = .cancelled
        case .partialFailure:
            self = Self.mostTelling(Array((error.partialErrorsByItemID ?? [:]).values)) ?? .failure
        default:
            self = .failure
        }
    }

    // An atomic save fails every item when one fails, and CloudKit names the others'
    // batchRequestFailed, which says only that something else failed.
    /// What the first of `errors` that isn't another item's failure means, or the first's, or nil
    /// when there are none.
    package static func mostTelling(_ errors: [any Error]) -> KeySharingError? {
        let cause = errors.first { ($0 as? CKError)?.code != .batchRequestFailed } ?? errors.first
        return cause.map { KeySharingError($0) }
    }
}
