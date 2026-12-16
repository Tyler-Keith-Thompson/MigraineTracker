/// Why a ``DataKey`` couldn't seal or open a message.
public enum SealingError: Error, Sendable, Hashable {
    /// The message couldn't be sealed.
    case cannotSeal
    /// The sealed message didn't open: it was sealed under another key, with other authenticated
    /// data, or changed after it was sealed.
    case cannotOpen
}
