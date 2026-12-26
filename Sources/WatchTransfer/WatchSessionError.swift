/// Why something couldn't be sent to the other device.
public enum WatchSessionError: Error, Sendable, Hashable {
    /// This device can't connect to another: a Mac, or an iPad.
    case unsupported
    /// The session's last activation failed, so nothing can be sent until a later one succeeds: the
    /// next launch's, or the iPhone's when the person switches watches.
    case notActivated
    /// WatchConnectivity refused a context because there is no watch app to read it: no watch is
    /// paired, or the watch app isn't installed on the one that is.
    case counterpartUnavailable
    /// WatchConnectivity refused a context for any other reason, such as being unable to keep it.
    case contextNotUpdated
    /// The other device was out of reach, so a message couldn't be sent to it.
    case unreachable
    /// A message was sent and no answer came back, or it couldn't be sent for any other reason than
    /// ``unreachable``.
    case messageNotAnswered
}
