public import Afluent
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
    // Unique: neither destination holds anything between batches. Nowhere until a server is
    // chosen; debug builds register UsageAnalyticsDrawer's DebugDrawerDestination.
    /// Where the records of the events the person consented to go: nowhere by default.
    public static let analyticsDestination = Factory { NullDestination() as AnalyticsDestination }
}
