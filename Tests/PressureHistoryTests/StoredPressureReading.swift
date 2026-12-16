import Foundation
import SwiftData

// The reading's model as the store's first version declared it, before the location's attributes:
// the same entity name, and so the same table, as PressureHistory's own model.
@Model
final class StoredPressureReading {
    var kilopascals: Double = 0
    var timestamp = Date(timeIntervalSinceReferenceDate: 0)
    var source: String = "barometer"

    init(kilopascals: Double, timestamp: Date, source: String) {
        self.kilopascals = kilopascals
        self.timestamp = timestamp
        self.source = source
    }
}
