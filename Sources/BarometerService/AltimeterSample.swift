import Foundation

/// One sample an ``Altimeter`` reports.
package struct AltimeterSample: Sendable, Hashable {
    /// The air pressure, in kilopascals.
    package let pressure: Double
    /// When the sample was taken.
    package let timestamp: Date

    /// A sample of `pressure` kilopascals, taken at `timestamp`.
    ///
    /// - Parameters:
    ///   - pressure: The air pressure, in kilopascals.
    ///   - timestamp: When the sample was taken.
    package init(pressure: Double, timestamp: Date) {
        self.pressure = pressure
        self.timestamp = timestamp
    }
}
