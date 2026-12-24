import Foundation

// WatchConnectivity's domain and codes are written out rather than read from WCError, so the Mac,
// which has no WatchConnectivity, tests the sorting too; WatchSessionErrorContextRefusalTests checks
// them against WCError where it exists.
extension WatchSessionError {
    /// WatchConnectivity's error domain.
    static let watchConnectivityDomain = "WCErrorDomain"
    /// `WCError.Code.deviceNotPaired`.
    static let deviceNotPairedCode = 7005
    /// `WCError.Code.watchAppNotInstalled`.
    static let watchAppNotInstalledCode = 7006

    /// Sorts WatchConnectivity's refusal of a context: ``counterpartUnavailable`` when no watch is
    /// paired or the watch app isn't installed, which are ordinary states rather than failures, and
    /// ``contextNotUpdated`` for anything else.
    ///
    /// - Parameter error: What `updateApplicationContext(_:)` threw.
    package init(contextRefusal error: any Error) {
        let error = error as NSError
        switch (error.domain, error.code) {
        case (Self.watchConnectivityDomain, Self.deviceNotPairedCode),
             (Self.watchConnectivityDomain, Self.watchAppNotInstalledCode):
            self = .counterpartUnavailable
        default:
            self = .contextNotUpdated
        }
    }
}
