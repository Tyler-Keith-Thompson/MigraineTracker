public import Afluent
import Clocks
import DependencyInjection
public import Events
import Mockable

// Traffluent's Destination restated as a seam of the app's, as Mockable mocks only a protocol it
// annotates, returning a unit of work as the app's other seams do; the client hands it, through
// AnalyticsDestinationAdapter, the records Traffluent's delivery lets through: none tracked while
// the person was opted out, and none let through before they last opted out.
/// Where the records of the events the person consented to go.
@Mockable
public protocol AnalyticsDestination: Sendable {
    /// Takes `batch`, as work that runs when it is executed and ends once the records are somewhere
    /// they won't be lost: they are then forgotten on the device.
    ///
    /// - Parameter batch: Records of tracked events, oldest first; never empty.
    /// - Returns: Work that ends once `batch` is taken, and never throws but `CancellationError`.
    func receive(_ batch: [EventRecord]) -> any AsynchronousUnitOfWork<Void>
}

/// The destination of an app with no analytics server: it takes every batch and keeps none.
struct NullDestination: AnalyticsDestination {
    func receive(_ batch: [EventRecord]) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask {}
    }
}

extension Container {
    // Unique: neither destination holds anything between batches. Debug builds register
    // UsageAnalyticsDrawer's DebugDrawerDestination.
    /// Where on the device the records of the events the person consented to go: nowhere by
    /// default.
    public static let analyticsDestination = Factory { NullDestination() as AnalyticsDestination }

    // Unique, as the on-device one: the app registers one PostHogDestination it made, which every
    // resolution returns. A second seam rather than a list in the first, so Traffluent's delivery
    // fans out to both, each with a buffer of its own: a server that doesn't answer never holds
    // back the drawer.
    /// The server the records of the events the person consented to go to: none by default; the
    /// app registers a ``PostHogDestination``.
    public static let analyticsServerDestination = Factory { NullDestination() as AnalyticsDestination }

    /// The clock the server destination waits on before it sends a batch again.
    package static let analyticsClock = Factory { AnyClock(ContinuousClock()) }
}
