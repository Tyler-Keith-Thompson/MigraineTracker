import Foundation
import SwiftData

/// Where a store keeps its entries.
enum MigraineLogStorage: Sendable {
    /// In memory, gone when the store is.
    case inMemory
    /// In the file at a URL.
    case file(URL)

    // SwiftData's own CloudKit mirroring stays off: `.automatic` would start it with the app's
    // iCloud entitlement, and carry the hour each record is filed in, in the clear. The records
    // sync sealed through the app's own sync instead (MigraineLogStore's sync calls).
    /// The SwiftData configuration that keeps entries here.
    var configuration: ModelConfiguration {
        switch self {
        case .inMemory: ModelConfiguration("MigraineLog", isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        case .file(let url): ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
        }
    }
}
