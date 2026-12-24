import Afluent
import Destinations
import Events
import os
import Trackers

// Traffluent's delivery already leaves out a record whose category the person denied after it was
// let through, even when they grant it again before it is handed over, and a batch left with none
// isn't handed over at all. What it doesn't recall is a batch already handed over: PostHog's keeps
// being sent again while the network fails, for as long as it takes. So the adapter follows the
// person's choice while a batch is out, and stops it once they opt out; the records are then
// forgotten, as the denial drops the rest of what was let through. A request already on its way
// can't be called back and may still arrive.
//
// It forwards nothing but receive(_:), as AnalyticsDestination has no finish(). Once a destination
// buffers (a server's, a vendor SDK's), give the seam one and forward Destination.finish() to it
// here, or what it holds at the delivery's end is never flushed.
/// Traffluent's destination over the app's: it hands each batch the delivery gives it to an
/// ``AnalyticsDestination`` and returns once that has taken it, or the person has opted out of
/// `consent`'s analytics since.
struct AnalyticsDestinationAdapter: Destination {
    private static let logger = Logger(subsystem: "UsageAnalytics", category: "AnalyticsDestinationAdapter")
    let destination: any AnalyticsDestination
    let consent: Consent

    func receive(_ batch: [EventRecord]) async {
        // Made before the batch goes, so a denial while it is out is seen.
        let statuses = consent.statuses(of: .analytics)
        let destination = destination
        await withTaskGroup { group in
            group.addTask {
                await Self.hand(batch, to: destination)
            }
            group.addTask {
                for await status in statuses where status == .denied {
                    return
                }
                // The statuses end with the tracker, which waits for this batch, so no denial is
                // coming: wait until the batch is taken, which cancels this.
                try? await SingleValueSubject<Void>().execute()
            }
            await group.next()
            group.cancelAll()
        }
    }

    private static func hand(_ batch: [EventRecord], to destination: any AnalyticsDestination) async {
        do {
            try await destination.receive(batch).execute()
        } catch is CancellationError {
            // The delivery ends with the process, or the person opted out: the records are then
            // forgotten as delivered, which loses a few usage events rather than holding them.
            logger.debug("A batch's sending was cancelled")
        } catch {
            // AnalyticsDestination throws nothing else; one that does has lost the batch, which
            // the store forgets as delivered.
            logger.error("A destination failed to take a batch: \(String(describing: error), privacy: .private)")
        }
    }
}
