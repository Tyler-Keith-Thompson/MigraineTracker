import Foundation

// The few parts of protobuf's wire format OTLP's messages take, written by hand: SwiftProtobuf would
// need opentelemetry-proto's generated messages, thousands of lines and a code generator in the build,
// for the dozen fields sent here. Fields are written in the order given, as protobuf allows; zero and
// empty values are written too, as a reader takes them the same as absent ones.
/// Bytes in protobuf's wire format.
struct ProtobufWriter {
    /// The bytes written so far.
    private(set) var bytes: [UInt8] = []

    /// How a field's value is laid out.
    private enum WireType: UInt64 {
        case varint = 0
        case fixed64 = 1
        case lengthDelimited = 2
    }

    /// Writes `value` as a base-128 varint, least significant group first.
    mutating func varint(_ value: UInt64) {
        var rest = value
        while rest >= 0x80 {
            bytes.append(UInt8(truncatingIfNeeded: rest) | 0x80)
            rest >>= 7
        }
        bytes.append(UInt8(rest))
    }

    /// Writes field `number`'s key for `wireType`.
    private mutating func key(_ number: UInt64, _ wireType: WireType) {
        varint(number << 3 | wireType.rawValue)
    }

    /// Writes an unsigned integer, enum or bool field as a varint.
    mutating func varintField(_ number: UInt64, _ value: UInt64) {
        key(number, .varint)
        varint(value)
    }

    /// Writes a `fixed64` field, little-endian.
    mutating func fixed64Field(_ number: UInt64, _ value: UInt64) {
        key(number, .fixed64)
        fixed64(value)
    }

    /// Writes a `double` field, its IEEE 754 bits little-endian.
    mutating func doubleField(_ number: UInt64, _ value: Double) {
        fixed64Field(number, value.bitPattern)
    }

    /// Writes a `string` field as its UTF-8 bytes.
    mutating func stringField(_ number: UInt64, _ value: String) {
        bytesField(number, Array(value.utf8))
    }

    /// Writes a `bytes` field.
    mutating func bytesField(_ number: UInt64, _ value: [UInt8]) {
        key(number, .lengthDelimited)
        varint(UInt64(value.count))
        bytes += value
    }

    /// Writes an embedded message field, its contents written by `contents`.
    mutating func messageField(_ number: UInt64, _ contents: (inout ProtobufWriter) -> Void) {
        var message = ProtobufWriter()
        contents(&message)
        bytesField(number, message.bytes)
    }

    /// Writes a packed repeated `fixed64` field.
    mutating func packedFixed64Field(_ number: UInt64, _ values: [UInt64]) {
        var packed = ProtobufWriter()
        for value in values {
            packed.fixed64(value)
        }
        bytesField(number, packed.bytes)
    }

    /// Writes eight bytes, least significant first.
    private mutating func fixed64(_ value: UInt64) {
        for shift in stride(from: 0, to: 64, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }
}
