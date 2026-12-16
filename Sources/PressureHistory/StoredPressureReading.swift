import BarometerService
import Foundation
import SwiftData

// The history will sync through the CloudKit private database (MT-20), which SwiftData supports
// only for models with no unique attributes, no required relationships, and a default or an
// optional for every property. This one has a default for each and no relationships, so turning
// sync on later needs no migration.
/// One reading as the store keeps it.
@Model
final class StoredPressureReading {
    /// The air pressure, in kilopascals.
    var kilopascals: Double = 0
    /// When the pressure was measured.
    var timestamp = Date(timeIntervalSinceReferenceDate: 0)
    /// Where the measurement came from: a ``/BarometerService/PressureSource`` raw value.
    var source: String = PressureSource.barometer.rawValue

    /// The stored form of `reading`.
    init(_ reading: PressureReading) {
        kilopascals = reading.pressure.converted(to: .kilopascals).value
        timestamp = reading.timestamp
        source = reading.source.rawValue
    }
}
