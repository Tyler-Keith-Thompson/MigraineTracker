import Foundation
import Synchronization

// A class around a Mutex, as a Mutex can't be copied into the escaping closures a mock's
// `willProduce` takes.
/// Keychain items by account, for a mocked Keychain to keep what it is given and give it back.
public final class KeychainItems: Sendable {
    private let items = Mutex<[String: Data]>([:])

    /// No items.
    public init() {}

    /// The item kept for `account`, or nil when there is none.
    public subscript(account: String) -> Data? {
        get { items.withLock { $0[account] } }
        set { items.withLock { $0[account] = newValue } }
    }

    /// The accounts that hold an item, in order.
    public var accounts: [String] {
        items.withLock { $0.keys.sorted() }
    }
}
