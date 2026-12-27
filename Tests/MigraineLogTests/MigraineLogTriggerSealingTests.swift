import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// How the file store seals an entry's triggers (layout 3), and what it reads from an entry sealed
// before entries had them (layout 2). The crypto is real; only the data key store, which reaches the
// Keychain, is a mock. Each test keeps its store in a directory of its own under the temporary
// directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogTriggerSealingTests {
    // Each trigger alone, every one, the longest name in letters of two bytes each, so the name's
    // slot is full, and names of one and 64 bytes.
    @Test(arguments: [
        Triggers(),
        Triggers([.poorSleep]),
        Triggers([.stress]),
        Triggers([.alcohol]),
        Triggers([.caffeine]),
        Triggers([.skippedMeal]),
        Triggers([.period]),
        Triggers([.brightLight]),
        Triggers([.strongSmell]),
        Triggers(Set(Trigger.allCases)),
        Triggers(other: try TriggerName("a")),
        Triggers(other: try TriggerName(String(repeating: "x", count: 64))),
        Triggers([.stress], other: try TriggerName(String(repeating: "é", count: 32))),
        Triggers(Set(Trigger.allCases), other: try TriggerName("Long drive"))
    ] as [Triggers])
    func everyTriggerIsSealedAndReadBackUnchanged(triggers: Triggers) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(
            id: UUID(),
            start: Date(timeIntervalSince1970: 1_797_349_320),
            end: nil,
            severity: nil,
            kind: .other(name: try PainName("Sinus pain")),
            triggers: triggers
        )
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

    @Test func entriesSealToTheSameLengthWhateverTheirTriggers() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let triggers = [
            Triggers(),
            Triggers([.stress]),
            Triggers(other: try TriggerName("a")),
            Triggers(Set(Trigger.allCases), other: try TriggerName(String(repeating: "x", count: 64)))
        ]
        let entries = triggers.enumerated().map { index, triggers in
            MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: TimeInterval(index)), end: nil, severity: nil, triggers: triggers)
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

    // The bit each trigger is kept as, which a later version must read the same way.
    @Test(arguments: [
        (Trigger.poorSleep, UInt8(0b0000_0001)),
        (.stress, 0b0000_0010),
        (.alcohol, 0b0000_0100),
        (.caffeine, 0b0000_1000),
        (.skippedMeal, 0b0001_0000),
        (.period, 0b0010_0000),
        (.brightLight, 0b0100_0000),
        (.strongSmell, 0b1000_0000)
    ] as [(Trigger, UInt8)])
    func eachTriggerIsSealedAsABitOfItsOwn(trigger: Trigger, expected: UInt8) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSinceReferenceDate: 0), end: nil, severity: nil, triggers: Triggers([trigger]))
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let label = Data("SealedMigraineEntry".utf8)
        // 2001-01-01 00:00:00 UTC is in hour 271,752 from 1970.
        let hour = withUnsafeBytes(of: Int64(271_752).bigEndian) { Data($0) }
        var actual: UInt8?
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
            let plaintext = try dataKey.open(stored.sealed, authenticating: Data([UInt8(label.count)]) + label + hour)
            actual = plaintext[plaintext.startIndex + 102]
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The triggers' byte (stress and a strong smell), the other's name's length, its UTF-8 bytes and
    // zeros to the end of its 64-byte slot, after the kind's 102 bytes and before when it changed.
    @Test func anEntrysPlaintextHoldsItsTriggersBitsTheOthersLengthItsBytesAndZerosAfterItsKind() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let triggers = Triggers([.stress, .strongSmell], other: try TriggerName("Jaw"))
        let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSinceReferenceDate: 0), end: nil, severity: nil, triggers: triggers)
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let label = Data("SealedMigraineEntry".utf8)
        // 2001-01-01 00:00:00 UTC is in hour 271,752 from 1970.
        let hour = withUnsafeBytes(of: Int64(271_752).bigEndian) { Data($0) }
        let stressAndStrongSmell: [UInt8] = [0b1000_0010]
        let length: [UInt8] = [3]
        let jaw: [UInt8] = [0x4A, 0x61, 0x77]
        let expected = Data(stressAndStrongSmell + length + jaw + [UInt8](repeating: 0, count: 61))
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
            actual = try dataKey.open(stored.sealed, authenticating: Data([UInt8(label.count)]) + label + hour).dropFirst(102).prefix(66)
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Two entries sealed as layout 2 laid them out, before entries had triggers: an ended, severe
    // headache, and joint pain in the knees with neither.
    @Test func aStoreWrittenBeforeEntriesHadTriggersReadsBackEveryEntryWithNone() async throws {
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
        // Layout 2: the layout, identifier, start, end's flag and end, severity, then the kind's
        // code, the joint location's and the name's length, and the name's slot of 64 bytes.
        func sealedAsLayoutTwo(id: UUID, start: Date, end: Date?, severity: UInt8, kind: [UInt8]) throws -> SealedVersion.SealedMigraineEntry {
            let hour = Int((start.timeIntervalSince1970 / 3_600).rounded(.down))
            // In typed parts, so the chain stays quick to type-check.
            let header: Data = Data([2]) + withUnsafeBytes(of: id.uuid) { Data($0) } + bigEndian(start.timeIntervalSinceReferenceDate)
            let ending: Data = Data([end == nil ? 0 : 1]) + bigEndian(end?.timeIntervalSinceReferenceDate ?? 0) + Data([severity])
            let plaintext: Data = header + ending + Data(kind) + Data(count: 64)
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
                kind: .headache,
                triggers: Triggers()
            ),
            MigraineEntry(
                id: secondID,
                start: Date(timeIntervalSince1970: 1_797_210_000),
                end: nil,
                severity: nil,
                kind: .jointPain(.knees),
                triggers: Triggers()
            )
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
                context.insert(try sealedAsLayoutTwo(
                    id: firstID,
                    start: Date(timeIntervalSince1970: 1_797_206_430),
                    end: Date(timeIntervalSince1970: 1_797_213_630),
                    severity: 3,
                    kind: [2, 0, 0]
                ))
                context.insert(try sealedAsLayoutTwo(
                    id: secondID,
                    start: Date(timeIntervalSince1970: 1_797_210_000),
                    end: nil,
                    severity: 0,
                    kind: [3, 2, 0]
                ))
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

    // An entry kept before entries had triggers takes them, and is sealed in this version's layout
    // after.
    @Test func anEntrySealedBeforeTriggersTakesThemWhenChanged() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let id = try #require(UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))
        let start = Date(timeIntervalSince1970: 1_797_206_430)
        let triggers = Triggers([.period], other: try TriggerName("Heat"))
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        let hour = Int((start.timeIntervalSince1970 / 3_600).rounded(.down))
        let label = Data("SealedMigraineEntry".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(hour).bigEndian) { Data($0) }
        // A migraine in layout 2, with no end or severity.
        let header: Data = Data([2]) + withUnsafeBytes(of: id.uuid) { Data($0) } + bigEndian(start.timeIntervalSinceReferenceDate)
        let plaintext: Data = header + Data(count: 10) + Data([1, 0, 0]) + Data(count: 64)
        let expectedEntries = [MigraineEntry(id: id, start: start, end: nil, severity: nil, kind: .migraine, triggers: triggers)]
        let expectedLayout: UInt8 = 4
        var actualEntries: [MigraineEntry] = []
        var actualLayout: UInt8?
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
                    hour: hour,
                    keyIdentifier: dataKey.identifier,
                    sealed: try dataKey.seal(plaintext, authenticating: authenticatedData)
                ))
                try context.save()
            }

            actualEntries = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.updateTriggers(of: MigraineEntry(id: id, start: start), to: triggers).execute()
                return try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            let container = try ModelContainer(
                for: SealedVersion.SealedMigraineEntry.self,
                configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
            )
            let stored = try #require(try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).first)
            actualLayout = try dataKey.open(stored.sealed, authenticating: authenticatedData).first
        }

        #expect(actualEntries == expectedEntries)
        #expect(actualLayout == expectedLayout)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Plaintexts no version writes, each sealed properly: layout 3's byte at layout 2's length is in
    // MigraineLogKindSealingTests; here layout 2's byte at layout 3's length, a layout no version
    // has, the other's name's length past its slot, a byte after the name that isn't zero, a name
    // that isn't UTF-8, one that isn't trimmed, and one that is all spaces.
    @Test(arguments: [
        DamagedTriggers(layout: 2, triggers: [0, 0], name: []),
        DamagedTriggers(layout: 4, triggers: [0, 0], name: []),
        DamagedTriggers(layout: 3, triggers: [0, 65], name: [0x61]),
        DamagedTriggers(layout: 3, triggers: [0, 1], name: [0x61, 0x62]),
        DamagedTriggers(layout: 3, triggers: [0, 0], name: [0x00, 0x61]),
        DamagedTriggers(layout: 3, triggers: [1, 1], name: [0xFF]),
        DamagedTriggers(layout: 3, triggers: [0, 2], name: [0x20, 0x61]),
        DamagedTriggers(layout: 3, triggers: [0, 1], name: [0x20])
    ])
    func triggersLaidOutAsNoVersionWritesThrowDamagedEntry(_ damaged: DamagedTriggers) async throws {
        let layout = damaged.layout
        let triggers = damaged.triggers
        let name = damaged.name
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        // A migraine that started at 1970-01-01T00:00:01Z with no end or severity, then the
        // triggers' two bytes and the name, padded with zeros to 168 bytes.
        // In typed parts, so the chain stays quick to type-check.
        let header: Data = Data([layout]) + Data(count: 16) + bigEndian(Date(timeIntervalSince1970: 1).timeIntervalSinceReferenceDate)
        let kind: Data = Data(count: 10) + Data([1, 0, 0]) + Data(count: 64)
        let laidOut: Data = header + kind + Data(triggers) + Data(name) + Data(count: 64)
        let plaintext = laidOut.prefix(168)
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

    // The same bytes as the cases above that throw, laid out properly: each listed trigger's bit
    // and a name, so the cases fail for the byte each changes and nothing else.
    @Test func triggersLaidOutAsThisVersionWritesThemOpen() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        // In typed parts, so the chain stays quick to type-check.
        let header: Data = Data([3]) + Data(count: 16) + bigEndian(Date(timeIntervalSince1970: 1).timeIntervalSinceReferenceDate)
        let kind: Data = Data(count: 10) + Data([1, 0, 0]) + Data(count: 64)
        let laidOut: Data = header + kind + Data([0b1111_1111, 1]) + Data([0x61]) + Data(count: 63)
        let label = Data("SealedMigraineEntry".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(0).bigEndian) { Data($0) }
        let expected = [Triggers(Set(Trigger.allCases), other: try TriggerName("a"))]
        var actual: [Triggers] = []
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
                    sealed: try dataKey.seal(laidOut, authenticating: authenticatedData)
                ))
                try context.save()
            }

            actual = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                    .map(\.triggers)
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

/// A layout, the triggers' two bytes and the name's bytes, laid out as no version writes them.
struct DamagedTriggers: Sendable {
    let layout: UInt8
    let triggers: [UInt8]
    let name: [UInt8]
}
