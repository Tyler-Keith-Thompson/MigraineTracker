import Foundation
import SwiftData

/// Where a store keeps its readings.
enum PressureHistoryStorage: Sendable {
    /// In memory, gone when the store is.
    case inMemory
    /// In the file at a URL.
    case file(URL)

    // Sync stays off until MT-20 turns on the CloudKit private database; `.automatic` would start
    // it as soon as the app gained an iCloud entitlement.
    /// The SwiftData configuration that keeps readings here.
    var configuration: ModelConfiguration {
        switch self {
        case .inMemory: ModelConfiguration("PressureHistory", isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        case .file(let url): .file(url)
        }
    }
}

extension ModelConfiguration {
    /// The history kept in the file at `url`.
    static func file(_ url: URL) -> ModelConfiguration {
        ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
    }
}
