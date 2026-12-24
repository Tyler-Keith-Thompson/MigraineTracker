import DependencyInjection
import Mockable

// A log shipper reads what a program logged and sends it to a log service. The person's one switch
// for sharing how they use the app (UsageAnalytics' AnalyticsClient) gates it, as people don't tell
// usage notes from reports of what went wrong. Rejected: a Traffluent destination, as Traffluent
// carries typed product events and leaves logs to logging tools.
/// Sends what went wrong in the app to Axiom while the person shares how they use the app.
///
/// OSLogClient reads the app's own log entries back from the system's log on the device and hands
/// them over; those at notice level or above (or info or debug, as the remote ``RemoteLogLevel``
/// says) go, each as its composed message: a value the code logged as public is in it, any other
/// shows as `<private>`, as the system's log keeps it. Each entry goes with its subsystem,
/// category, level and time, the app's version, the system's version and the kind of device, and
/// nothing else: no name, identifier or location. This module's own entries never go, nor any of
/// the category "OnDevice".
///
/// Nothing is queued while the person doesn't share how they use the app, nor anything logged
/// before they turned sharing on; turning it off drops what waits to be sent. A send that fails
/// keeps its entries for the next one, the newest 1,000 logged in the last day.
@Mockable
public protocol LogShipper: Sendable {
    /// Takes and sends the app's log entries until the task running it is cancelled.
    ///
    /// Returns at once, starting nothing, when `configuration` holds no token or the token or the
    /// dataset can't be sent to Axiom. The composition root sets OSLogClient up before, only when
    /// the build carries a token; until it is set up, nothing is read.
    ///
    /// - Parameter configuration: Where the entries go, whose they are, and what is said of the app
    ///   and the device with each.
    func run(_ configuration: LogShippingConfiguration) async
}

extension Container {
    // Unique: the shipper keeps nothing between runs, and the app runs one for as long as it runs.
    /// The shipper the app runs; tests register a `MockLogShipper`, or resolve the real one over
    /// mocked seams.
    public static let logShipper = Factory { _LogShipper() as LogShipper }
}
