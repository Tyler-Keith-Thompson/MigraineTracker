import Foundation
import SwiftData

// The reading's model as each version of the store declared it: those before sealing, to write the
// stores they left behind, and this one's, to change what a store keeps. Each keeps the entity name,
// and so the table, its version wrote, which SwiftData takes from the class's own name; the enums
// keep them apart here.

/// The store's first version, before readings had a location.
enum FirstVersion {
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
}

/// The store's second version, with each reading's location, in the clear.
enum LocationVersion {
    @Model
    final class StoredPressureReading {
        var kilopascals: Double = 0
        var timestamp = Date(timeIntervalSinceReferenceDate: 0)
        var source: String = "barometer"
        var latitude: Double?
        var longitude: Double?

        init(kilopascals: Double, timestamp: Date, source: String, latitude: Double?, longitude: Double?) {
            self.kilopascals = kilopascals
            self.timestamp = timestamp
            self.source = source
            self.latitude = latitude
            self.longitude = longitude
        }
    }
}

/// The sealed models as this version declares them, to change a sealed record where it is kept, as
/// someone with the store's file could. A container for the store holds both
/// (`SealedVersion.schema`); one with the readings alone is the store as it was before hourly
/// summaries.
enum SealedVersion {
    /// Both sealed models, as the store opens them.
    static var schema: Schema {
        Schema([SealedPressureReading.self, SealedHourlyPressure.self])
    }

    @Model
    final class SealedPressureReading {
        #Index<SealedPressureReading>([\.hour])

        var hour: Int = 0
        var keyIdentifier = Data()
        var sealed = Data()
        var syncName = ""
        var synced = false

        init(hour: Int, keyIdentifier: Data, sealed: Data) {
            self.hour = hour
            self.keyIdentifier = keyIdentifier
            self.sealed = sealed
        }
    }

    @Model
    final class SealedHourlyPressure {
        #Index<SealedHourlyPressure>([\.hour])

        var hour: Int = 0
        var keyIdentifier = Data()
        var sealed = Data()
        var syncName = ""
        var synced = false

        init(hour: Int, keyIdentifier: Data, sealed: Data) {
            self.hour = hour
            self.keyIdentifier = keyIdentifier
            self.sealed = sealed
        }
    }
}
