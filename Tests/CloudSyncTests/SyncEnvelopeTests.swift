import CloudSync
import EnvelopeEncryption
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

// The payload a record carries: the record's kind and that kind's layout, the hour it is filed in
// and the store's sealed record, sealed together under the key the record names, bound to its name
// and the envelope's layout, padded to whole blocks. The crypto is real.
@Suite
struct SyncEnvelopeTests {
    @Test func aPayloadOpensToTheKindLayoutHourAndRecordItWasSealedWith() throws {
        let dataKey = DataKey()
        let sealed = Data([9, 8, 7])
        let payload = try SyncEnvelope.seal(sealed, kind: .entry, hour: 499_224, name: "name", with: dataKey)
        let record = CloudRecord(name: "name", layout: 1, keyIdentifier: dataKey.identifier, payload: payload)
        let expected = SyncEnvelope.Opened(kind: "entry", layout: 4, hour: 499_224, sealed: sealed)

        let actual = try SyncEnvelope.open(record, with: dataKey)

        #expect(actual == expected)
    }

    @Test func theEnvelopesLayoutIsOne() {
        let expected = 1

        let actual = SyncEnvelope.layout

        #expect(actual == expected)
    }

    // A payload passed off under another record's name or layout doesn't open.
    @Test(arguments: [
        CloudRecord(name: "other", layout: 1, keyIdentifier: Data(), payload: Data()),
        CloudRecord(name: "name", layout: 2, keyIdentifier: Data(), payload: Data())
    ])
    func aPayloadUnderAnotherNameOrLayoutThrowsCannotOpen(binding: CloudRecord) throws {
        let dataKey = DataKey()
        let payload = try SyncEnvelope.seal(Data([1]), kind: .entry, hour: 1, name: "name", with: dataKey)
        let record = CloudRecord(name: binding.name, layout: binding.layout, keyIdentifier: dataKey.identifier, payload: payload)

        #expect(throws: SealingError.cannotOpen) { try SyncEnvelope.open(record, with: dataKey) }
    }

    @Test func aPayloadOpenedWithAnotherKeyThrowsCannotOpen() throws {
        let payload = try SyncEnvelope.seal(Data([1]), kind: .entry, hour: 1, name: "name", with: DataKey())
        let record = CloudRecord(name: "name", layout: 1, keyIdentifier: Data(), payload: payload)

        #expect(throws: SealingError.cannotOpen) { try SyncEnvelope.open(record, with: DataKey()) }
    }

    // A reading, a summary and an entry seal to payloads of one length, so the length says nothing
    // of which a record holds: the stores' sealed records, 239 bytes for a reading in layout 6, 80
    // for a summary in layout 2 and 205 for an entry in layout 4, fit one block of 320 bytes with the kind, the
    // layouts and the hour, sealed under AES-GCM with its 12-byte nonce and 16-byte tag.
    @Test func aReadingASummaryAndAnEntryPayloadAreTheSameLength() throws {
        let dataKey = DataKey()
        let expected = [320 + 28, 320 + 28, 320 + 28]

        let actual = try [
            SyncEnvelope.seal(Data(count: 239), kind: .reading, hour: 1, name: "a", with: dataKey),
            SyncEnvelope.seal(Data(count: 80), kind: .hourly, hour: 1, name: "a", with: dataKey),
            SyncEnvelope.seal(Data(count: 205), kind: .entry, hour: 1, name: "a", with: dataKey)
        ].map(\.count)

        #expect(actual == expected)
    }

    // The boundaries of a block: the plaintext (4 + the kind + 8 + 8 + 4 + the record) fills one
    // block exactly with "entry" and a 291-byte record, and takes a second with one byte more.
    @Test(arguments: [(0, 320), (291, 320), (292, 640)])
    func aPayloadIsPaddedToWholeBlocks(recordLength: Int, expectedPlaintext: Int) throws {
        let dataKey = DataKey()
        let expected = expectedPlaintext + 28

        let actual = try SyncEnvelope.seal(Data(count: recordLength), kind: .entry, hour: 1, name: "a", with: dataKey).count

        #expect(actual == expected)
    }

    // Built by hand in the envelope's layout, so a payload sealed by another version opens: the
    // label and the name each after its length as a big-endian UInt32, then the layout as a
    // big-endian Int64; inside, the kind after its length as a big-endian UInt32, its layout and
    // the hour as big-endian Int64s, the record after its length as a big-endian UInt32, then any
    // padding.
    @Test func aPayloadSealedInTheEnvelopesLayoutOpens() throws {
        let dataKey = DataKey()
        func field(_ data: Data) -> Data {
            withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) } + data
        }
        func integer(_ value: Int64) -> Data {
            withUnsafeBytes(of: value.bigEndian) { Data($0) }
        }
        let authenticatedData = field(Data("CloudSync record".utf8)) + field(Data("ab".utf8)) + integer(1)
        let message = field(Data("entry".utf8)) + integer(4) + integer(499_224) + field(Data([9, 8, 7])) + Data(count: 5)
        let payload = try dataKey.seal(message, authenticating: authenticatedData)
        let record = CloudRecord(name: "ab", layout: 1, keyIdentifier: dataKey.identifier, payload: payload)
        let expected = SyncEnvelope.Opened(kind: "entry", layout: 4, hour: 499_224, sealed: Data([9, 8, 7]))

        let actual = try SyncEnvelope.open(record, with: dataKey)

        #expect(actual == expected)
    }

    // Built by hand in the envelope's layout, each cut short of a field it should hold: none, part of
    // the kind's length, the kind (4 + 5 bytes) and no layout, no hour, no record's length, no
    // record, and part of the record.
    @Test(arguments: [0, 3, 9, 17, 25, 29, 31])
    func aPayloadCutShortThrowsCannotOpen(length: Int) throws {
        let dataKey = DataKey()
        func field(_ data: Data) -> Data {
            withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) } + data
        }
        func integer(_ value: Int64) -> Data {
            withUnsafeBytes(of: value.bigEndian) { Data($0) }
        }
        let authenticatedData = field(Data("CloudSync record".utf8)) + field(Data("name".utf8)) + integer(1)
        let message = field(Data("entry".utf8)) + integer(4) + integer(1) + field(Data([9, 8, 7]))
        let payload = try dataKey.seal(message.prefix(length), authenticating: authenticatedData)
        let record = CloudRecord(name: "name", layout: 1, keyIdentifier: dataKey.identifier, payload: payload)

        #expect(throws: SealingError.cannotOpen) { try SyncEnvelope.open(record, with: dataKey) }
    }

    @Test func aKindThatIsNotUTF8ThrowsCannotOpen() throws {
        let dataKey = DataKey()
        func field(_ data: Data) -> Data {
            withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) } + data
        }
        func integer(_ value: Int64) -> Data {
            withUnsafeBytes(of: value.bigEndian) { Data($0) }
        }
        let authenticatedData = field(Data("CloudSync record".utf8)) + field(Data("name".utf8)) + integer(1)
        let message = field(Data([0xFF, 0xFE])) + integer(4) + integer(1) + field(Data([9]))
        let payload = try dataKey.seal(message, authenticating: authenticatedData)
        let record = CloudRecord(name: "name", layout: 1, keyIdentifier: dataKey.identifier, payload: payload)

        #expect(throws: SealingError.cannotOpen) { try SyncEnvelope.open(record, with: dataKey) }
    }

    // A kind a later version writes seals and opens as any other, for the version that reads it.
    @Test func aKindThisVersionDoesNotKnowOpensAsItWasSealed() throws {
        let dataKey = DataKey()
        let expected = SyncEnvelope.Opened(kind: "sleep", layout: 1, hour: 3, sealed: Data([1, 2]))
        let payload = try SyncEnvelope.seal(expected, name: "sleep", with: dataKey)
        let record = CloudRecord(name: "sleep", layout: 1, keyIdentifier: dataKey.identifier, payload: payload)

        let actual = try SyncEnvelope.open(record, with: dataKey)

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`.
    @Test("Any kind, hour and record open as sealed, in whole blocks", .tags(.randomized))
    func anyKindHourAndRecordOpenAsSealed() async {
        let dataKey = DataKey()
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let kind = RecordKind.allCases[generator.integer(in: 0 ... RecordKind.allCases.count - 1)]
            let hour = generator.integer(in: -1_000_000_000 ... 1_000_000_000)
            let sealed = Data((0 ..< generator.integer(in: 0 ... 600)).map { _ in UInt8(generator.integer(in: 0 ... 255)) })
            let name = UUID(uuid: (0 ..< 16).reduce(into: [UInt8]()) { bytes, _ in bytes.append(UInt8(generator.integer(in: 0 ... 255))) }
                .withUnsafeBytes { $0.load(as: uuid_t.self) }).uuidString
            let expected = SyncEnvelope.Opened(kind: kind.rawValue, layout: kind.layout, hour: hour, sealed: sealed)
            // The naive length: the fields, rounded up to the next whole block, then the nonce and tag.
            let fields = 4 + kind.rawValue.utf8.count + 8 + 8 + 4 + sealed.count
            let expectedLength = (fields + 319) / 320 * 320 + 28

            let payload = try? SyncEnvelope.seal(sealed, kind: kind, hour: hour, name: name, with: dataKey)
            let actual: SyncEnvelope.Opened? = payload.flatMap { payload in
                try? SyncEnvelope.open(CloudRecord(name: name, layout: 1, keyIdentifier: dataKey.identifier, payload: payload), with: dataKey)
            }

            #expect(actual == expected)
            #expect(payload?.count == expectedLength)
        }
    }
}
