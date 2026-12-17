import Foundation

// Shared by a batch of readings' user info and a pressure report's context, which both carry
// numbers this way: the Double's bits, most significant byte first, so the number that arrives equals
// the one sent to the bit.
extension Double {
    /// The number's 8 bytes: its bits, most significant byte first.
    var bigEndianBytes: Data {
        withUnsafeBytes(of: bitPattern.bigEndian) { Data($0) }
    }

    /// The finite number whose bits `bytes` hold, as ``bigEndianBytes`` writes them, or nil when they
    /// aren't 8 bytes or aren't a finite number.
    init?(bigEndianBytes bytes: some Collection<UInt8>) {
        guard bytes.count == 8 else { return nil }
        let number = Double(bitPattern: bytes.reduce(0) { $0 << 8 | UInt64($1) })
        guard number.isFinite else { return nil }
        self = number
    }
}
