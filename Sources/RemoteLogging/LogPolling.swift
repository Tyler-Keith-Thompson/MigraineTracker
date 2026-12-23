import DependencyInjection
import Mockable
import OSLogClient

/// The polling of the system's log of this process, which hands each entry it reads to the drivers
/// started on it.
@Mockable
package protocol LogPolling: Sendable {
    /// Hands `driver` every entry read from now on, and starts reading.
    ///
    /// Does nothing when the polling hasn't been set up. Starting a driver already started changes
    /// nothing.
    ///
    /// - Parameter driver: The driver to hand entries to.
    func start(_ driver: LogDriver) async

    /// Hands `driver` no more entries; once no driver is left, the reading stops.
    ///
    /// - Parameter driver: A driver ``start(_:)`` was given.
    func stop(_ driver: LogDriver) async
}

extension Container {
    // Unique: OSLogClient keeps the one polling of the process itself.
    /// The polling the shipper starts while the person shares; tests register a `MockLogPolling`.
    package static let logPolling = Factory { _LogPolling() as LogPolling }
}
