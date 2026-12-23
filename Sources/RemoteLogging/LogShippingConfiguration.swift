/// Where the app's log entries go, which of them go, and what is said of the app and the device with
/// each.
public struct LogShippingConfiguration: Sendable, Equatable {
    /// The Axiom API token that may ingest into ``dataset``; `nil` or blank sends nothing.
    public var token: String?
    /// The Axiom dataset the entries go to.
    public var dataset: String
    /// The subsystems of the app's own loggers: only their entries are read and sent.
    public var subsystems: Set<String>
    /// The app's version, the system's version and the kind of device, sent with each entry.
    public var context: RemoteLogContext

    /// A configuration of these values.
    ///
    /// - Parameters:
    ///   - token: The Axiom API token that may ingest into `dataset`; `nil` or blank sends nothing.
    ///   - dataset: The Axiom dataset the entries go to.
    ///   - subsystems: The subsystems of the app's own loggers.
    ///   - context: What is said of the app and the device with each entry.
    public init(token: String?, dataset: String, subsystems: Set<String>, context: RemoteLogContext) {
        self.token = token
        self.dataset = dataset
        self.subsystems = subsystems
        self.context = context
    }
}
