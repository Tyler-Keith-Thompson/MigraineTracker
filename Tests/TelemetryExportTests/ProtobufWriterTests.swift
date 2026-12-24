import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
@testable import TelemetryExport
import Testing

@Suite
struct ProtobufWriterTests {
    static let varints: [(UInt64, [UInt8])] = [
        (0, [0x00]),
        (1, [0x01]),
        (127, [0x7F]),
        (128, [0x80, 0x01]),
        (300, [0xAC, 0x02]),
        (UInt64.max, [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01])
    ]

    @Test(arguments: varints)
    func aVarintIsWrittenSevenBitsAtATimeLeastSignificantFirst(value: UInt64, expected: [UInt8]) {
        var sut = ProtobufWriter()

        sut.varint(value)

        #expect(sut.bytes == expected)
    }

    @Test func eachFieldIsItsKeyThenItsValueInItsWireType() {
        var sut = ProtobufWriter()
        let expected: [UInt8] = [
            0x08, 0x96, 0x01,
            0x11, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
            0x1A, 0x02, 0x68, 0x69,
            0x22, 0x02, 0x08, 0x01,
            0x2A, 0x10, 0x01, 0, 0, 0, 0, 0, 0, 0, 0x02, 0, 0, 0, 0, 0, 0, 0,
            0x31, 0, 0, 0, 0, 0, 0, 0xF8, 0x3F
        ]

        sut.varintField(1, 150)
        sut.fixed64Field(2, 0x0807_0605_0403_0201)
        sut.stringField(3, "hi")
        sut.messageField(4) { $0.varintField(1, 1) }
        sut.packedFixed64Field(5, [1, 2])
        sut.doubleField(6, 1.5)

        #expect(sut.bytes == expected)
    }

    @Test func anEmptyStringOrMessageIsItsKeyAndALengthOfZero() {
        var sut = ProtobufWriter()
        let expected: [UInt8] = [0x0A, 0x00, 0x12, 0x00]

        sut.stringField(1, "")
        sut.messageField(2) { _ in }

        #expect(sut.bytes == expected)
    }

    // Against the naive reader: whatever fields are written, they read back as written.
    @Test(.tags(.randomized))
    func whateverIsWrittenReadsBackAsWritten() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let characters = Array("abcdefghijklmnopqrstuvwxyz0123456789 .é😀")
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            var sut = ProtobufWriter()
            var expected: [ProtobufField] = []
            for _ in 0 ..< generator.integer(in: 0 ... 12) {
                let number = UInt64(generator.integer(in: 1 ... 5_000))
                switch generator.integer(in: 0 ... 3) {
                case 0:
                    let value = generator.next() >> UInt64(generator.integer(in: 0 ... 63))
                    sut.varintField(number, value)
                    expected.append(.init(number: number, value: .varint(value)))
                case 1:
                    let value = generator.next()
                    sut.fixed64Field(number, value)
                    expected.append(.init(number: number, value: .fixed64(value)))
                case 2:
                    let length = generator.integer(in: 0 ... 200)
                    let text = String((0 ..< length).map { _ in characters[generator.integer(in: 0 ... characters.count - 1)] })
                    sut.stringField(number, text)
                    expected.append(.init(number: number, value: .bytes(Array(text.utf8))))
                default:
                    let inner = generator.next()
                    sut.messageField(number) { $0.varintField(1, inner) }
                    var message = ProtobufWriter()
                    message.varintField(1, inner)
                    expected.append(.init(number: number, value: .bytes(message.bytes)))
                }
            }

            let actual = try? ProtobufFields(sut.bytes)

            #expect(actual?.fields == expected)
        }
    }
}
