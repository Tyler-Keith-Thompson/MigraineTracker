import Foundation

// Shared by a migraine's user info and a receipt's, which both carry an identifier this way.
extension UUID {
    /// The identifier's 16 bytes.
    var bytes: Data {
        withUnsafeBytes(of: uuid) { Data($0) }
    }

    /// The identifier `bytes` hold, or nil when they aren't 16 bytes.
    init?(bytes: Data) {
        let bytes = [UInt8](bytes)
        guard bytes.count == 16 else { return nil }
        self.init(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
