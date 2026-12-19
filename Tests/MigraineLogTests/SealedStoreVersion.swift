import Foundation
import SwiftData

/// The sealed model as this version declares it, to change a sealed entry where it is kept, as
/// someone with the store's file could. It keeps the entity name, and so the table, the store
/// writes, which SwiftData takes from the class's own name; the enum keeps it apart from the
/// module's own type.
enum SealedVersion {
    @Model
    final class SealedMigraineEntry {
        #Index<SealedMigraineEntry>([\.hour])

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
