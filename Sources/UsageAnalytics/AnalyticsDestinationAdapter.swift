import Afluent
import Destinations
import Events
import os

// Traffluent's delivery already leaves out a record whose category the person denied after it was
// let through, even when they grant it again before it is handed over, and a batch left with none
// isn't handed over at all. Of a batch already handed over, HTTPDestination, which PostHog's
// destination sends through, leaves the denied records out of every attempt it still has to make,
// as the delivery binds what was withdrawn to the task receive runs in, which the unit of work's
// task inherits. A request already on its way can't be called back and may still arrive. The
// drawer's destination takes a batch at once, so nothing is left to stop there.
//
// It forwards nothing but receive(_:), as AnalyticsDestination has no finish(). Once a destination
// buffers (a server's, a vendor SDK's), give the seam one and forward Destination.finish() to it
// here, or what it holds at the delivery's end is never flushed.
/// Traffluent's destination over the app's: it hands each batch the delivery gives it to an
/// ``AnalyticsDestination`` and returns once that has taken it.
struct AnalyticsDestinationAdapter: Destination {
    private static let logger = Logger(subsystem: "UsageAnalytics", category: "AnalyticsDestinationAdapter")
    let destination: any AnalyticsDestination

    func receive(_ batch: [EventRecord]) async {
        do {
            try await destination.receive(batch).execute()
        } catch is CancellationError {
            // The delivery ends with the process: the records stay in the store for the next launch.
            Self.logger.debug("A batch's sending was cancelled")
        } catch {
            // AnalyticsDestination throws nothing else; one that does has lost the batch, which
            // the store forgets as delivered.
            Self.logger.error("A destination failed to take a batch: \(String(describing: error), privacy: .private)")
        }
    }
}
