import BarometerService
import Foundation
import SwiftData

// Kept only to read stores written before readings were sealed, once, when they are rewritten
// sealed (PressureHistoryMigration.swift). The type keeps the entity name those versions wrote,
// which SwiftData takes from the class's own name, so it sits inside an enum to keep the name free
// of a second meaning here. The location's two attributes came after the first stores were
// written; being optional, they open those stores by lightweight migration, their readings with
// no location.
/// The store's model before readings were sealed.
enum PlaintextPressureHistory {
    /// One reading as stores written before sealing kept it, in the clear.
    @Model
    final class StoredPressureReading {
        /// The air pressure, in kilopascals.
        var kilopascals: Double = 0
        /// When the pressure was measured.
        var timestamp = Date(timeIntervalSinceReferenceDate: 0)
        /// Where the measurement came from: a ``/BarometerService/PressureSource`` raw value.
        var source: String = PressureSource.barometer.rawValue
        /// Roughly where the person was, in degrees north, or nil when the reading has no location.
        var latitude: Double?
        /// Roughly where the person was, in degrees east, or nil when the reading has no location.
        var longitude: Double?

        // @Model asks for an initializer; the store only ever fetches these.
        init() {}
    }
}

extension PressureReading {
    /// The reading `stored` holds, or nil when its source isn't one this version knows.
    init?(_ stored: PlaintextPressureHistory.StoredPressureReading) {
        guard let source = PressureSource(rawValue: stored.source) else { return nil }
        self.init(
            pressure: Measurement(value: stored.kilopascals, unit: UnitPressure.kilopascals),
            timestamp: stored.timestamp,
            source: source,
            location: Coordinate(latitude: stored.latitude, longitude: stored.longitude)
        )
    }
}

extension Coordinate {
    // Both or neither: those versions wrote the two together, so one without the other is a record no
    // version of the app wrote, and a point with half its position is no point.
    /// The point `latitude` and `longitude` give, or nil unless both are there.
    fileprivate init?(latitude: Double?, longitude: Double?) {
        guard let latitude, let longitude else { return nil }
        self.init(latitude: latitude, longitude: longitude)
    }
}
