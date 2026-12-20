import EnvelopeEncryption
import Foundation

// The store files each record by its hour in the clear, which it needs for range reads on the
// device; in iCloud that hour would say when each migraine started and each reading was taken, and
// the record's kind would say which records are migraines. So the kind, its layout and the hour
// travel sealed with the record, under the key the record names, and the record's name and the
// envelope's layout are bound in as authenticated data, so a payload can't be passed off under
// another record's name. The sealed bytes are padded to a whole number of blocks, as the stores'
// sealed records differ in length by kind (a reading's 238 bytes, an entry's 205, a summary's 79),
// which would otherwise tell an entry from a reading by the payload's length. A block of 320 bytes
// is the smallest multiple of 64 that holds the largest of them with its envelope (a reading's 269
// bytes), so each kind takes one block, and a later layout a little larger still fits.
/// The sealed payload a ``CloudRecord`` carries: the record's kind and that kind's layout, the hour
/// it is filed in and the record as the store keeps it, sealed together under the key the record
/// names.
///
/// In the clear, every record holds the same: its random name, the envelope's ``layout``, the
/// identifier of the key it is sealed under and a payload of a whole number of ``blockSize``
/// blocks. iCloud still keeps the times each record was made and changed in its own system fields,
/// which no field of ours can seal: those say when the person's devices synced, and, for a pain
/// entry changed later, that something was changed then.
package enum SyncEnvelope {
    /// The layout of the envelope this version seals, and the newest it opens.
    package static let layout = 1

    /// The payload is padded to a whole number of blocks of this many bytes.
    package static let blockSize = 320

    /// The payload of a record named `name`, of `kind` in its layout, filed in `hour`.
    ///
    /// - Parameters:
    ///   - sealed: The record as the store keeps it.
    ///   - kind: Its kind, written in ``RecordKind/layout``.
    ///   - hour: The hour it is filed in.
    ///   - name: The record's name.
    ///   - dataKey: The key the record names.
    /// - Returns: The payload.
    /// - Throws: ``/EnvelopeEncryption/SealingError/cannotSeal`` when sealing failed.
    package static func seal(_ sealed: Data, kind: RecordKind, hour: Int, name: String, with dataKey: DataKey) throws(SealingError) -> Data {
        try seal(Opened(kind: kind.rawValue, layout: kind.layout, hour: hour, sealed: sealed), name: name, with: dataKey)
    }

    /// The payload of a record named `name` holding `opened`, in the envelope's ``layout``.
    ///
    /// - Parameters:
    ///   - opened: What the payload holds.
    ///   - name: The record's name.
    ///   - dataKey: The key the record names.
    /// - Returns: The payload.
    /// - Throws: ``/EnvelopeEncryption/SealingError/cannotSeal`` when sealing failed.
    package static func seal(_ opened: Opened, name: String, with dataKey: DataKey) throws(SealingError) -> Data {
        let kind = Data(opened.kind.utf8)
        let plaintext = bigEndian(UInt32(kind.count)) + kind
            + bigEndian(Int64(opened.layout))
            + bigEndian(Int64(opened.hour))
            + bigEndian(UInt32(opened.sealed.count)) + opened.sealed
        let padding = (blockSize - plaintext.count % blockSize) % blockSize
        return try dataKey.seal(plaintext + Data(count: padding), authenticating: authenticatedData(name: name, layout: layout))
    }

    /// What `record`'s payload holds.
    ///
    /// - Parameters:
    ///   - record: The record.
    ///   - dataKey: The key it names.
    /// - Returns: What its payload holds.
    /// - Throws: ``/EnvelopeEncryption/SealingError/cannotOpen`` when the payload doesn't open
    ///   with `dataKey` bound to the record's name and layout, or doesn't hold what an envelope
    ///   holds.
    package static func open(_ record: CloudRecord, with dataKey: DataKey) throws(SealingError) -> Opened {
        let opened = try dataKey.open(record.payload, authenticating: authenticatedData(name: record.name, layout: record.layout))
        var reader = Reader(bytes: opened)
        guard let kindLength = reader.integer(UInt32.self),
              let kind = reader.bytes(Int(kindLength)).flatMap({ String(data: $0, encoding: .utf8) }),
              let layout = reader.integer(Int64.self),
              let hour = reader.integer(Int64.self),
              let sealedLength = reader.integer(UInt32.self),
              let sealed = reader.bytes(Int(sealedLength))
        else { throw .cannotOpen }
        return Opened(kind: kind, layout: Int(layout), hour: Int(hour), sealed: sealed)
    }

    /// What a payload holds.
    package struct Opened: Sendable, Hashable {
        /// What the record holds, as ``RecordKind`` names it; a later version may name others.
        package let kind: String
        /// The layout of what it holds, which a later version may raise past what this one reads.
        package let layout: Int
        /// The hour the record is filed in.
        package let hour: Int
        /// The record as the store keeps it.
        package let sealed: Data

        /// What a payload holds: `sealed`, of `kind` in `layout`, filed in `hour`.
        package init(kind: String, layout: Int, hour: Int, sealed: Data) {
            self.kind = kind
            self.layout = layout
            self.hour = hour
            self.sealed = sealed
        }
    }

    /// A label and the name, each after its length, then the layout, so no two records' fields
    /// run together into the same bytes.
    private static func authenticatedData(name: String, layout: Int) -> Data {
        [label, Data(name.utf8)].reduce(into: Data()) { data, field in
            data += bigEndian(UInt32(field.count)) + field
        } + bigEndian(Int64(layout))
    }

    private static func bigEndian(_ value: some FixedWidthInteger) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private static let label = Data("CloudSync record".utf8)
}

/// Reads an envelope's fields from the front of its bytes, each nil when too few are left.
private struct Reader {
    let data: Data
    private var offset = 0

    init(bytes: Data) {
        data = bytes
    }

    mutating func bytes(_ count: Int) -> Data? {
        guard count >= 0, data.count - offset >= count else { return nil }
        let start = data.startIndex + offset
        offset += count
        return Data(data[start ..< start + count])
    }

    mutating func integer<Value: FixedWidthInteger>(_: Value.Type) -> Value? {
        bytes(MemoryLayout<Value>.size).map { $0.reduce(Value.zero) { $0 << 8 | Value($1) } }
    }
}
