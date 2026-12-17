/// Why user info couldn't be sent to the other device.
public enum WatchSessionError: Error, Sendable, Hashable {
    /// This device can't connect to another: a Mac, or an iPad.
    case unsupported
    /// The session's last activation failed, so nothing can be sent until a later one succeeds: the
    /// next launch's, or the iPhone's when the person switches watches.
    case notActivated
    /// WatchConnectivity refused a context: no watch is paired, the watch app isn't installed, or it
    /// couldn't keep the context.
    case contextNotUpdated
}
