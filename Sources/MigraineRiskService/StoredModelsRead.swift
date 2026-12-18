import MigraineLog
import MigrainePrediction

/// What reading the stored models came to.
enum StoredModelsRead {
    /// The models kept, none when none is.
    case read([PainKind.Category: StoredMigraineModel])
    /// Models are kept that can never be opened: as good as none, and the next ones kept replace them.
    case lost
    /// The models kept couldn't be read for now, as before the device's first unlock.
    case unreadable

    /// The models kept, none when there are none to use, which fits each kind again.
    var models: [PainKind.Category: StoredMigraineModel] {
        switch self {
        case .read(let models): models
        case .lost, .unreadable: [:]
        }
    }

    /// The alert record kept for `kind`, a new one when there is none or it is lost, or `nil` when it
    /// couldn't be read for now.
    func alertRecord(of kind: PainKind.Category) -> HighRiskAlert? {
        switch self {
        case .read(let models): models[kind]?.alert ?? HighRiskAlert()
        case .lost: HighRiskAlert()
        case .unreadable: nil
        }
    }
}

extension MigraineModelStoreError {
    // A file sealed under another key, changed, or whose key is lost or won't unwrap stays that way;
    // one that couldn't be read before the first unlock, or whose key couldn't be had then, reads
    // later.
    /// Whether the models kept can never be opened.
    var losesTheModel: Bool {
        switch self {
        case .wrongDataKey, .damaged, .missingDataKey, .cannotUnwrapDataKey:
            return true
        case .cannotRead, .cannotSave, .dataKeyUnavailable:
            return false
        }
    }
}
