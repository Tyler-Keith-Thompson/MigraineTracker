import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// What the file store keeps on disk, and what it does with the data key it is given. The crypto is
// real; only the data key store, which reaches the Keychain, is a mock (these tests also run on the
// Mac and in the watch simulator, where the Keychain refuses them). Each test keeps its store in a directory of its own under the temporary
// directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogSealingTests {
    @Test func noFileOfTheStoreHoldsAnEntrysStartEndOrIdentifierInTheClear() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let id = try #require(UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))
        let start = Date(timeIntervalSince1970: 1_765_432_123.5)
        let end = Date(timeIntervalSince1970: 1_765_445_678.25)
        let entry = MigraineEntry(id: id, start: start, end: end, severity: .severe)
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        // Each time as SQLite or a text encoding would write it: the double's bytes in either order,
        // and its decimal digits; and the identifier's bytes and its text.
        func encodings(of value: Double) -> [Data] {
            [
                withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) },
                withUnsafeBytes(of: value.bitPattern.littleEndian) { Data($0) },
                Data(String(value).utf8)
            ]
        }
        let times = [
            start.timeIntervalSinceReferenceDate,
            start.timeIntervalSince1970,
            end.timeIntervalSinceReferenceDate,
            end.timeIntervalSince1970
        ]
        let needles = times.flatMap(encodings) + [
            withUnsafeBytes(of: id.uuid) { Data($0) },
            Data(id.uuidString.utf8),
            Data(id.uuidString.lowercased().utf8)
        ]
        // What makes finding nothing mean something: the scan reads the store's files, and the
        // store holds the entry.
        let expectedFiles = ["MigraineLog.store", "MigraineLog.store-shm", "MigraineLog.store-wal"]
        let expectedEntries = [entry]
        let expected: [Data] = []
        var actualFiles: [String] = []
        var actualEntries: [MigraineEntry] = []
        var actual: [Data] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                // Read while the store is open, so its write-ahead log and shared memory are there too.
                let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                actualFiles = files.map(\.lastPathComponent).sorted()
                let bytes = try files.map { try Data(contentsOf: $0) }
                actual = needles.filter { needle in bytes.contains { $0.range(of: needle) != nil } }
            }
        }

        #expect(actualFiles == expectedFiles)
        #expect(actualEntries == expectedEntries)
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreReopenedUnderAnotherKeyThrowsWrongDataKeyFromEntriesAndAppend() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader).dataKey().willReturn(DataKey())
            .dataKey(identifiedBy: .any).willThrow(.missing)
        let expected: [MigraineLogError?] = [.wrongDataKey, .wrongDataKey]
        var actual: [MigraineLogError?] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                do {
                    _ = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    actual.append(error as? MigraineLogError)
                }
                do {
                    try await sut.append(entry).execute()
                } catch {
                    actual.append(error as? MigraineLogError)
                }
            }
        }

        #expect(actual == expected)
        // The second call throws what the first found without asking for the key again.
        verify(reader).dataKey().called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreWithSealedEntriesAndNoKeptKeyThrowsMissingDataKeyAndMakesNoNewKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willReturn(DataKey())
        let expected: [MigraineLogError?] = [.missingDataKey, .missingDataKey]
        var actual: [MigraineLogError?] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                do {
                    _ = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    actual.append(error as? MigraineLogError)
                }
                do {
                    try await sut.append(entry).execute()
                } catch {
                    actual.append(error as? MigraineLogError)
                }
            }
        }

        #expect(actual == expected)
        // The second call throws what the first found without asking for the key again.
        verify(reader).dataKey().called(.once)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aNewStoreWithNoKeptKeyMakesOneOnceAndSealsUnderIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let second = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let made = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willReturn(made)
        let reader = MockDataKeyStore()
        given(reader).dataKey().willReturn(made)
        let expected = [first, second]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(first).execute()
                try await sut.append(second).execute()
            }

            // Opened under the key made, the entries come back.
            actual = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                return try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        verify(dataKeys).makeDataKey(for: .value(.personLogged)).called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The key the pressure history made is the one kept, so the log asks for it and makes none.
    @Test func aNewStoreSealsUnderTheDataKeyAlreadyKept() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let kept = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(kept)
            .makeDataKey(for: .any).willReturn(DataKey())
        let expected = [kept.identifier]
        var actual: [Data] = []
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
            actual = try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).map(\.keyIdentifier)
        }

        #expect(actual == expected)
        verify(dataKeys).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test(arguments: [DataKeyError.locked, .failure, .alreadyExists])
    func aDataKeyThatCannotBeReadThrowsDataKeyUnavailableAndIsAskedForAgain(_ failure: DataKeyError) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(failure)
        let expected: [MigraineLogError?] = [.dataKeyUnavailable, .dataKeyUnavailable]
        var actual: [MigraineLogError?] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                for _ in 0 ..< 2 {
                    do {
                        _ = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    } catch {
                        actual.append(error as? MigraineLogError)
                    }
                }
            }
        }

        #expect(actual == expected)
        verify(dataKeys).dataKey().called(2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aKeptKeyThatDoesNotUnwrapThrowsCannotUnwrapDataKeyWithoutAskingAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(DataKeyError.cannotUnwrap)
        let expected: [MigraineLogError?] = [.cannotUnwrapDataKey, .cannotUnwrapDataKey]
        var actual: [MigraineLogError?] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                for _ in 0 ..< 2 {
                    do {
                        _ = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    } catch {
                        actual.append(error as? MigraineLogError)
                    }
                }
            }
        }

        #expect(actual == expected)
        verify(dataKeys).dataKey().called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aDeviceKeyThatDoesNotUnwrapWhenMakingAKeyThrowsCannotUnwrapDataKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willThrow(DataKeyError.cannotUnwrap)
        let expected = MigraineLogError.cannotUnwrapDataKey
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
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

    @Test(arguments: [DataKeyError.locked, .failure, .alreadyExists])
    func aDataKeyThatCannotBeMadeThrowsDataKeyUnavailable(_ failure: DataKeyError) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willThrow(failure)
        let expected = MigraineLogError.dataKeyUnavailable
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    try await Container.migraineLogFileStore(url).append(entry).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // On the first launch the pressure history and the log can both find no key and both make one;
    // the Keychain keeps the first, so the other reads that one and seals under it.
    @Test func aKeyTheOtherStoreMadeMeanwhileIsReadAgainAndSealedUnder() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let kept = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey().willReturn(kept)
            .makeDataKey(for: .any).willThrow(DataKeyError.alreadyExists)
        let reader = MockDataKeyStore()
        given(reader).dataKey().willReturn(kept)
        let expected = [entry]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            // Opened under the key the other store made, the entry comes back.
            actual = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                return try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        verify(dataKeys).makeDataKey(for: .any).called(.once)
        verify(dataKeys).dataKey().called(2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aKeyTheOtherStoreMadeMeanwhileThatDoesNotUnwrapThrowsCannotUnwrapDataKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey().willThrow(DataKeyError.cannotUnwrap)
            .makeDataKey(for: .any).willThrow(DataKeyError.alreadyExists)
        let expected = MigraineLogError.cannotUnwrapDataKey
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    try await Container.migraineLogFileStore(url).append(entry).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCouldNotGetItsKeyOpensOnTheNextCallOnceItCan() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        // Locked before the first unlock, then unlocked.
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(DataKeyError.locked).dataKey().willReturn(DataKey())
        let expectedError = MigraineLogError.dataKeyUnavailable
        let expectedEntries = [entry]
        var actualError: MigraineLogError?
        var actualEntries: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }

                let sut = Container.migraineLogFileStore(url)
                do {
                    try await sut.append(entry).execute()
                } catch {
                    actualError = error as? MigraineLogError
                }
                try await sut.append(entry).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualEntries == expectedEntries)
        // Asked once by the call that failed and once by the one that opened the store; the third
        // call goes through the store already open.
        verify(dataKeys).dataKey().called(2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aSealedEntryChangedInTheFileThrowsDamagedEntry() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected = MigraineLogError.damagedEntry
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }
            // One bit of the ciphertext flipped, with this version's model (SealedStoreVersion.swift).
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let stored = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).first)
                var sealed = stored.sealed
                sealed[sealed.startIndex + 20] ^= 0x01
                stored.sealed = sealed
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

    @Test func aSealedEntryMovedToAnotherHourInTheFileThrowsDamagedEntry() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected = MigraineLogError.damagedEntry
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }
            // Filed an hour later, with this version's model (SealedStoreVersion.swift).
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let stored = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).first)
                stored.hour += 1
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

    @Test func anEntrySealedUnderAnotherKeyAmongTheStoresThrowsWrongDataKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entries = [MigraineEntry(start: Date(timeIntervalSince1970: 1)), MigraineEntry(start: Date(timeIntervalSince1970: 18_001))]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
            .dataKey(identifiedBy: .any).willThrow(.missing)
        let expected = MigraineLogError.wrongDataKey
        var actual: MigraineLogError?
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
            // The later entry's key identifier made another key's, with this version's model
            // (SealedStoreVersion.swift): the store's check when it opens reads the first entry
            // kept, and the query reads both.
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let descriptor = FetchDescriptor<SealedVersion.SealedMigraineEntry>(predicate: #Predicate { $0.hour == 5 })
                let later = try #require(try context.fetch(descriptor).first)
                later.keyIdentifier = DataKey().identifier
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

    @Test func entriesWithAndWithoutAnEndOrSeveritySealToTheSameLength() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entries = [
            MigraineEntry(start: Date(timeIntervalSince1970: 1)),
            MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 2), end: Date(timeIntervalSince1970: 3), severity: .severe)
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        // The nonce, the 177-byte plaintext and the tag.
        let expected = [205, 205]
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

    // Bound to its own label, so a pressure reading sealed under the same key and hour isn't taken
    // for a migraine, nor a migraine for a reading.
    @Test func anEntryIsSealedBoundToTheLabelsLengthTheLabelAndTheHour() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 7_200))
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let label = Data("SealedMigraineEntry".utf8)
        let readingLabel = Data("SealedPressureReading".utf8)
        let hour = withUnsafeBytes(of: Int64(2).bigEndian) { Data($0) }
        let otherHour = withUnsafeBytes(of: Int64(3).bigEndian) { Data($0) }
        // With the label's length first; without it; at another hour; and as a pressure reading's.
        let labelLength = Data([UInt8(label.count)])
        let readingLabelLength = Data([UInt8(readingLabel.count)])
        let candidates: [Data] = [
            labelLength + label + hour,
            label + hour,
            labelLength + label + otherHour,
            readingLabelLength + readingLabel + hour
        ]
        let expected = [true, false, false, false]
        var actual: [Bool] = []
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
            actual = candidates.map { authenticatedData in (try? dataKey.open(stored.sealed, authenticating: authenticatedData)) != nil }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Big-endian fields at fixed offsets: layout 4, the identifier's bytes, the start, the end's
    // flag and the end, the severity's code, then the kind's code, the joint location's, the name's
    // length and its slot of 64 bytes, then no triggers: their byte, the other's name's length and
    // its slot of 64 bytes, all zeros; then when it was appended, read from the phone's clock
    // between the two times the test takes, and 0, as it isn't deleted.
    @Test func anEntrysPlaintextIsItsLayoutIdentifierStartEndSeverityKindTriggersAndWhenItChanged() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let id = try #require(UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))
        let entry = MigraineEntry(
            id: id,
            start: Date(timeIntervalSinceReferenceDate: 1.5),
            end: Date(timeIntervalSinceReferenceDate: -2),
            severity: .moderate,
            kind: .jointPain(.knees)
        )
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let label = Data("SealedMigraineEntry".utf8)
        // 2001-01-01 00:00:01.5 UTC is in hour 271,752 from 1970: 978,307,200 seconds over 3,600.
        let hour = withUnsafeBytes(of: Int64(271_752).bigEndian) { Data($0) }
        let identifierBytes: [UInt8] = [0x0F, 0x1E, 0x2D, 0x3C, 0x4B, 0x5A, 0x69, 0x78, 0x87, 0x96, 0xA5, 0xB4, 0xC3, 0xD2, 0xE1, 0xF0]
        let startBytes = withUnsafeBytes(of: Double(1.5).bitPattern.bigEndian) { [UInt8]($0) }
        let endBytes = withUnsafeBytes(of: Double(-2).bitPattern.bigEndian) { [UInt8]($0) }
        let layout: [UInt8] = [4]
        let hasEnd: [UInt8] = [1]
        let moderate: [UInt8] = [2]
        let jointPainInTheKnees: [UInt8] = [3, 2]
        let noName = [UInt8](repeating: 0, count: 65)
        let noTriggers = [UInt8](repeating: 0, count: 66)
        let expected = Data(layout + identifierBytes + startBytes + hasEnd + endBytes + moderate + jointPainInTheKnees + noName + noTriggers)
        let expectedDeleted: UInt8 = 0
        var actual: Data?
        var before = Date.distantFuture
        var after = Date.distantPast
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                before = Date()
                try await Container.migraineLogFileStore(url).append(entry).execute()
                after = Date()
            }
            // Read with this version's model (SealedStoreVersion.swift).
            let container = try ModelContainer(
                for: SealedVersion.SealedMigraineEntry.self,
                configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
            )
            let stored = try #require(try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).first)
            actual = try dataKey.open(stored.sealed, authenticating: Data([UInt8(label.count)]) + label + hour)
        }
        let plaintext = try #require(actual)
        let modified = Date(timeIntervalSinceReferenceDate: Double(bitPattern: plaintext[168 ..< 176].reduce(0) { $0 << 8 | UInt64($1) }))

        #expect(plaintext.count == 177)
        #expect(plaintext.prefix(168) == expected)
        #expect(modified >= before && modified <= after)
        #expect(plaintext.last == expectedDeleted)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
