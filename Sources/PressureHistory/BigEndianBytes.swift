import Foundation

extension Double {
    /// The double's bits, most significant byte first.
    var bigEndianBytes: Data {
        bitPattern.bigEndianBytes
    }

    /// The double whose bits `bytes` hold, most significant byte first.
    ///
    /// - Parameter bytes: Eight bytes.
    init(bigEndian bytes: ArraySlice<UInt8>) {
        self.init(bitPattern: bytes.reduce(0) { $0 << 8 | UInt64($1) })
    }
}

extension FixedWidthInteger {
    /// The integer's bytes, most significant first.
    var bigEndianBytes: Data {
        withUnsafeBytes(of: bigEndian) { Data($0) }
    }
}
