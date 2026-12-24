import Foundation

/// One field: its number and value.
struct ProtobufField: Equatable {
    enum Value: Equatable {
        case varint(UInt64)
        case fixed64(UInt64)
        case bytes([UInt8])
    }

    let number: UInt64
    let value: Value
}

// A naive reader of protobuf's wire format, written from the format's description alone, which the
// tests read the exporter's bodies back with: the reference the writer is checked against.
/// The fields of one protobuf message, in the order written.
struct ProtobufFields: Equatable {
    /// Why bytes couldn't be read as a message.
    struct Malformed: Error {}

    let fields: [ProtobufField]

    /// The fields `bytes` holds.
    ///
    /// - Throws: ``Malformed`` for bytes that end in the middle of a field or use another wire type.
    init(_ bytes: [UInt8]) throws {
        var fields: [ProtobufField] = []
        var index = 0
        func varint() throws -> UInt64 {
            var value: UInt64 = 0
            var shift: UInt64 = 0
            while true {
                guard index < bytes.count, shift < 64 else { throw Malformed() }
                let byte = bytes[index]
                index += 1
                value |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return value }
                shift += 7
            }
        }
        while index < bytes.count {
            let key = try varint()
            let number = key >> 3
            switch key & 7 {
            case 0:
                fields.append(ProtobufField(number: number, value: .varint(try varint())))
            case 1:
                guard index + 8 <= bytes.count else { throw Malformed() }
                let value = bytes[index ..< index + 8].reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                index += 8
                fields.append(ProtobufField(number: number, value: .fixed64(value)))
            case 2:
                let length = Int(try varint())
                guard length >= 0, index + length <= bytes.count else { throw Malformed() }
                fields.append(ProtobufField(number: number, value: .bytes(Array(bytes[index ..< index + length]))))
                index += length
            default:
                throw Malformed()
            }
        }
        self.fields = fields
    }

    /// The fields read from `data`.
    init(_ data: Data) throws {
        try self.init([UInt8](data))
    }

    /// Every value of field `number`, in order.
    func all(_ number: UInt64) -> [ProtobufField.Value] {
        fields.filter { $0.number == number }.map(\.value)
    }

    /// Every embedded message of field `number`, in order.
    func messages(_ number: UInt64) throws -> [ProtobufFields] {
        try all(number).map { value in
            guard case .bytes(let bytes) = value else { throw Malformed() }
            return try ProtobufFields(bytes)
        }
    }

    /// The one embedded message of field `number`.
    func message(_ number: UInt64) throws -> ProtobufFields {
        let found = try messages(number)
        guard found.count == 1, let message = found.first else { throw Malformed() }
        return message
    }

    /// The one string of field `number`.
    func string(_ number: UInt64) throws -> String {
        guard case .bytes(let bytes)? = all(number).first, all(number).count == 1 else { throw Malformed() }
        guard let text = String(bytes: bytes, encoding: .utf8) else { throw Malformed() }
        return text
    }

    /// The one byte string of field `number`, or `nil` without one.
    func bytes(_ number: UInt64) -> [UInt8]? {
        guard case .bytes(let bytes)? = all(number).first else { return nil }
        return bytes
    }

    /// The one varint of field `number`, or `nil` without one.
    func varint(_ number: UInt64) -> UInt64? {
        guard case .varint(let value)? = all(number).first else { return nil }
        return value
    }

    /// The one fixed64 of field `number`, or `nil` without one.
    func fixed64(_ number: UInt64) -> UInt64? {
        guard case .fixed64(let value)? = all(number).first else { return nil }
        return value
    }

    /// The one double of field `number`, or `nil` without one.
    func double(_ number: UInt64) -> Double? {
        fixed64(number).map(Double.init(bitPattern:))
    }

    /// The key-value pairs of field `number`, each a `KeyValue` with a string `AnyValue`.
    func attributes(_ number: UInt64) throws -> [String: String] {
        var pairs: [String: String] = [:]
        for keyValue in try messages(number) {
            pairs[try keyValue.string(1)] = try keyValue.message(2).string(1)
        }
        return pairs
    }

    /// The keys of field `number`'s key-value pairs, in order.
    func attributeKeys(_ number: UInt64) throws -> [String] {
        try messages(number).map { try $0.string(1) }
    }
}
