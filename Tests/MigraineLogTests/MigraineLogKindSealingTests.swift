import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// How the file store seals an entry's kind (layout 2, and layout 3 after it), and what it reads from
// an entry sealed before entries had one (layout 1). The kind's codes below are checked in layout 2's
// bytes, which this version still reads, and layout 3 lays the kind out the same way. The crypto is real; only the data key store, which reaches the
// Keychain, is a mock. Each test keeps its store in a directory of its own under the temporary
// directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogKindSealingTests {
    // The longest name, in letters of two bytes each, so the name's slot is full.
    @Test(arguments: [
        PainKind.migraine,
        .headache,
        .jointPain(nil),
        .jointPain(.hands),
        .jointPain(.knees),
        .jointPain(.hips),
        .jointPain(.back),
        .jointPain(.other),
        .backPain,
        .other(name: try PainName("Sinus pain")),
        .other(name: try PainName(String(repeating: "é", count: 32)))
    ] as [PainKind])
    func everyKindIsSealedAndReadBackUnchanged(kind: PainKind) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: kind)
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected = [entry]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            actual = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func entriesOfEveryKindSealToTheSameLengthWhateverTheirName() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let kinds: [PainKind] = [
            .migraine,
            .jointPain(.hips),
            .other(name: try PainName("a")),
            .other(name: try PainName(String(repeating: "x", count: 64)))
        ]
        let entries = kinds.enumerated().map { index, kind in
            MigraineEntry(start: Date(timeIntervalSince1970: TimeInterval(index)), kind: kind)
        }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        // The nonce, the 177-byte plaintext and the tag.
        let expected = [205, 205, 205, 205]
        var actual: [Int] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                for entry in entries {
                    try await sut.append(entry).execute()
                }
            }
            // Read with this version's model (SealedStoreVersion.swift).
            let container = try ModelContainer(
                for: SealedVersion.SealedMigraineEntry.self,
                configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
            )
            actual = try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).map(\.sealed.count)
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The kind's code 5, no joint location, the name's length, its UTF-8 bytes and zeros to the end
    // of its 64-byte slot, at bytes 35 to 101, before the triggers.
    @Test func anOtherKindsPlaintextHoldsItsCodeNoLocationTheNamesLengthItsBytesAndZeros() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSinceReferenceDate: 0), kind: .other(name: try PainName("Jaw")))
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let label = Data("SealedMigraineEntry".utf8)
        // 2001-01-01 00:00:00 UTC is in hour 271,752 from 1970.
        let hour = withUnsafeBytes(of: Int64(271_752).bigEndian) { Data($0) }
        let other: [UInt8] = [5, 0, 3]
        let jaw: [UInt8] = [0x4A, 0x61, 0x77]
        let expected = Data(other + jaw + [UInt8](repeating: 0, count: 61))
        var actual: Data?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }
            // Read with this version's model (SealedStoreVersion.swift).
            let container = try ModelContainer(
                for: SealedVersion.SealedMigraineEntry.self,
                configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
            )
            let stored = try #require(try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).first)
            actual = try dataKey.open(stored.sealed, authenticating: Data([UInt8(label.count)]) + label + hour).subdata(in: 35 ..< 102)
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Two entries sealed as layout 1 laid them out, before entries had a kind: one ended and severe,
    // one with neither.
    @Test func aStoreWrittenBeforeEntriesHadAKindReadsBackEveryEntryAsAMigraine() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let firstID = try #require(UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))
        let secondID = try #require(UUID(uuidString: "11111111-2222-3333-4444-555555555555"))
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        func sealedAsLayoutOne(id: UUID, start: Date, end: Date?, severity: UInt8) throws -> SealedVersion.SealedMigraineEntry {
            let hour = Int((start.timeIntervalSince1970 / 3_600).rounded(.down))
            let plaintext = Data([1]) + withUnsafeBytes(of: id.uuid) { Data($0) } + bigEndian(start.timeIntervalSinceReferenceDate)
                + Data([end == nil ? 0 : 1]) + bigEndian(end?.timeIntervalSinceReferenceDate ?? 0) + Data([severity])
            let label = Data("SealedMigraineEntry".utf8)
            let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(hour).bigEndian) { Data($0) }
            return SealedVersion.SealedMigraineEntry(
                hour: hour,
                keyIdentifier: dataKey.identifier,
                sealed: try dataKey.seal(plaintext, authenticating: authenticatedData)
            )
        }
        let expected = [
            MigraineEntry(
                id: firstID,
                start: Date(timeIntervalSince1970: 1_797_206_430),
                end: Date(timeIntervalSince1970: 1_797_213_630),
                severity: .severe,
                kind: .migraine
            ),
            MigraineEntry(id: secondID, start: Date(timeIntervalSince1970: 1_797_210_000), end: nil, severity: nil, kind: .migraine)
        ]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(try sealedAsLayoutOne(
                    id: firstID,
                    start: Date(timeIntervalSince1970: 1_797_206_430),
                    end: Date(timeIntervalSince1970: 1_797_213_630),
                    severity: 3
                ))
                context.insert(try sealedAsLayoutOne(id: secondID, start: Date(timeIntervalSince1970: 1_797_210_000), end: nil, severity: 0))
                try context.save()
            }

            actual = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        #expect(actual.allSatisfy { $0.changedAt == nil })
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Plaintexts no version writes, each sealed properly: layout 1's byte at layout 2's length,
    // layout 2's byte at layout 1's, layout 3's at layout 2's, kind codes 0 and 6, a joint location on
    // a headache, location code 6, a name on a migraine, an other kind with no name, a name's length
    // past its slot, a byte after the name that isn't zero, a name that isn't UTF-8, and one that
    // isn't trimmed.
    @Test(arguments: [
        ((UInt8(1), 102), ([UInt8(1), 0, 0], [UInt8]())),
        ((UInt8(2), 35), ([UInt8(1), 0, 0], [])),
        ((UInt8(3), 102), ([UInt8(1), 0, 0], [])),
        ((UInt8(2), 102), ([UInt8(0), 0, 0], [])),
        ((UInt8(2), 102), ([UInt8(6), 0, 0], [])),
        ((UInt8(2), 102), ([UInt8(2), 1, 0], [])),
        ((UInt8(2), 102), ([UInt8(3), 6, 0], [])),
        ((UInt8(2), 102), ([UInt8(1), 0, 1], [0x61])),
        ((UInt8(2), 102), ([UInt8(5), 0, 0], [])),
        ((UInt8(2), 102), ([UInt8(5), 0, 65], [0x61])),
        ((UInt8(2), 102), ([UInt8(5), 0, 1], [0x61, 0x62])),
        ((UInt8(2), 102), ([UInt8(5), 0, 1], [0xFF])),
        ((UInt8(2), 102), ([UInt8(5), 0, 2], [0x20, 0x61]))
    ] as [((UInt8, Int), ([UInt8], [UInt8]))])
    func anEntryLaidOutAsNoVersionWritesThrowsDamagedEntry(shape: (layout: UInt8, length: Int), bytes: (kind: [UInt8], name: [UInt8])) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        // An entry that started at 1970-01-01T00:00:01Z with no end or severity, then the kind's
        // three bytes and the name, padded with zeros and cut to `length`.
        let laidOut = Data([shape.layout]) + Data(count: 16) + bigEndian(Date(timeIntervalSince1970: 1).timeIntervalSinceReferenceDate)
            + Data(count: 10) + Data(bytes.kind) + Data(bytes.name) + Data(count: 64)
        let plaintext = laidOut.prefix(shape.length)
        let label = Data("SealedMigraineEntry".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(0).bigEndian) { Data($0) }
        let expected = MigraineLogError.damagedEntry
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(SealedVersion.SealedMigraineEntry(
                    hour: 0,
                    keyIdentifier: dataKey.identifier,
                    sealed: try dataKey.seal(plaintext, authenticating: authenticatedData)
                ))
                try context.save()
            }

            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    _ = try await Container.migraineLogFileStore(url)
                        .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                        .execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func anEndFlagOtherThanZeroOrOneThrowsDamagedEntry() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        // A migraine that started at 1970-01-01T00:00:01Z, its end flag 2, then no end, no severity,
        // and no location or name.
        let plaintext = Data([2]) + Data(count: 16) + bigEndian(Date(timeIntervalSince1970: 1).timeIntervalSinceReferenceDate)
            + Data([2]) + Data(count: 9) + Data([1, 0, 0]) + Data(count: 64)
        let label = Data("SealedMigraineEntry".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(0).bigEndian) { Data($0) }
        let expected = MigraineLogError.damagedEntry
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(SealedVersion.SealedMigraineEntry(
                    hour: 0,
                    keyIdentifier: dataKey.identifier,
                    sealed: try dataKey.seal(plaintext, authenticating: authenticatedData)
                ))
                try context.save()
            }

            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    _ = try await Container.migraineLogFileStore(url)
                        .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                        .execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
