import Foundation
import SwiftData

/// Where a store keeps its readings.
enum PressureHistoryStorage: Sendable {
    /// In memory, gone when the store is.
    case inMemory
    /// In the file at a URL.
    case file(URL)

    // SwiftData's own CloudKit mirroring stays off: `.automatic` would start it with the app's
    // iCloud entitlement, and carry the hour each record is filed in, in the clear. The records
    // sync sealed through the app's own sync instead (PressureHistoryStore's sync calls).
    /// The SwiftData configuration that keeps readings here.
    var configuration: ModelConfiguration {
        switch self {
        case .inMemory: ModelConfiguration("PressureHistory", isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        case .file(let url): .file(url)
        }
    }
}

extension PressureHistoryStorage {
    // One schema for both: a summary and the readings it came from are written in one save, which
    // only one store can make atomic. A store written before summaries existed opens with it by
    // lightweight migration, which adds the summaries' table.
    /// The models a sealed store keeps: readings, and hourly summaries of old ones.
    static var sealedModels: [any PersistentModel.Type] {
        [SealedPressureReading.self, SealedHourlyPressure.self]
    }
}

extension ModelConfiguration {
    /// The history kept in the file at `url`.
    static func file(_ url: URL) -> ModelConfiguration {
        ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
    }
}
