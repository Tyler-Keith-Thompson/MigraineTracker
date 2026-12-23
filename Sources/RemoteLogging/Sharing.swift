import Afluent
import Clocks
import Foundation
import UsageAnalytics

/// Whether the shipper takes entries, as the person's consent changes.
struct Sharing {
    let analytics: any AnalyticsClient
    let driver: RemoteLogDriver
    let polling: any LogPolling
    let sender: LogSender

    /// Asks for the person's consent now and every `interval` until the task is cancelled, starting
    /// the driver while they share and stopping it, and dropping what waits, once they don't.
    func follow(every interval: Duration, on clock: AnyClock<Duration>) async {
        var isSharing = false
        isSharing = await check(wasSharing: isSharing)
        // The timer ends once the task is cancelled.
        for await _ in TimerSequence.publish(every: interval, clock: clock) {
            isSharing = await check(wasSharing: isSharing)
        }
        if isSharing {
            driver.stopSharing()
            await polling.stop(driver)
        }
    }

    // Started again on each check while the person shares, so a polling set up after the first
    // check still gets the driver.
    /// Starts or stops the driver as the person's consent now says, and returns whether they share.
    private func check(wasSharing: Bool) async -> Bool {
        guard analytics.isGranted else {
            if wasSharing {
                driver.stopSharing()
                await polling.stop(driver)
                await sender.drop(loggedBefore: Date())
            }
            return false
        }
        if !wasSharing {
            driver.startSharing(at: Date())
        }
        await polling.start(driver)
        return true
    }
}
