import Foundation
import SwiftData

/// Where a store keeps its entries.
enum MigraineLogStorage: Sendable {
    /// In memory, gone when the store is.
    case inMemory
    /// In the file at a URL.
    case file(URL)

    // Sync stays off until MT-20 turns on the CloudKit private database; `.automatic` would start
    // it as soon as the app gained an iCloud entitlement.
    /// The SwiftData configuration that keeps entries here.
    var configuration: ModelConfiguration {
        switch self {
        case .inMemory: ModelConfiguration("MigraineLog", isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        case .file(let url): ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
        }
    }
}
