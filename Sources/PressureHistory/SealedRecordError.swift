/// Why a sealed record didn't open.
enum SealedRecordError: Error, Sendable, Hashable {
    /// It was sealed under another key than the store's: the store holds another key's records,
    /// which no one record's fault explains.
    case wrongDataKey
    /// It was changed after it was sealed, or laid out as no version writes.
    case damaged
}
