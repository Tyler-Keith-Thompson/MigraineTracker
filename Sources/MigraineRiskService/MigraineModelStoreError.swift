/// Why the stored model couldn't be read or kept.
public enum MigraineModelStoreError: Error, Hashable, Sendable {
    /// The file is there but couldn't be read, as before the device's first unlock.
    case cannotRead
    /// The model couldn't be sealed or written; the store holds the one before.
    case cannotSave
    /// The model was sealed under another data key.
    case wrongDataKey
    /// The model was changed after it was sealed, or isn't a model this version reads.
    case damaged
    /// A model is kept but no data key is, so it can't be opened and no new key is made over it.
    case missingDataKey
    /// The data key kept doesn't open with this device's key.
    case cannotUnwrapDataKey
    /// The data key couldn't be read or made otherwise, as before the device's first unlock.
    case dataKeyUnavailable
}
