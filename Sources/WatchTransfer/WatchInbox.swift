import DependencyInjection
import Foundation
import Mockable
import os

/// The iPhone's one reader of what the watch sends: each delivery goes to the receiver for what it
/// holds.
@Mockable
public protocol WatchInbox: Sendable {
    /// Activates the watch session, then hands each user info the watch sends to the receiver for
    /// it, one at a time and in the order it arrived, until the session's deliveries end: a batch of
    /// readings to ``PressureReadingReceiver``, anything else to ``MigraineReceiver``.
    ///
    /// User info with a batch's key that doesn't hold one is dropped, after it is logged.
    ///
    /// Call it once, as the app launches; it returns only when the session's deliveries end.
    func run() async
}

// One reader, as the session's deliveries can have only one, routing by the key each kind of user
// info holds; a migraine and a receipt have keys of their own, so whatever isn't a batch goes to the
// migraine receiver, which drops what holds no migraine. One delivery at a time, so two copies of a
// migraine that arrive together can't both find the log without it (MigraineReceiver).
struct _WatchInbox: WatchInbox {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "WatchInbox")
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    @ConstructorInjected(Container.migraineReceiver) private var migraines: MigraineReceiver
    @ConstructorInjected(Container.pressureReadingReceiver) private var readings: PressureReadingReceiver

    func run() async {
        session.activate()
        for await userInfo in session.receivedUserInfo {
            guard PressureReadingBatch.isBatch(userInfo) else {
                await migraines.receive(userInfo)
                continue
            }
            do {
                await readings.receive(try PressureReadingBatch(userInfo: userInfo))
            } catch {
                // Nothing of what arrived is logged: it may hold readings.
                Self.logger.error("Dropped readings from the watch that don't read as a batch")
            }
        }
    }
}

extension Container {
    // Unique: the inbox holds nothing of its own; the session and the receivers it hands to are
    // resolved as it is made.
    /// The iPhone's one reader of what the watch sends.
    public static let watchInbox = Factory { _WatchInbox() as WatchInbox }
}
