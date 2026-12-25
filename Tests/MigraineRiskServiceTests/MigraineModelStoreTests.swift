import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import Testing
@testable import MigraineRiskService

// The store in memory and in a file, each resolved through its factory. Each file test keeps its
// store in a directory of its own under the temporary directory, removed in a `defer` however the
// test ends. A model whose weights are whole quarters, so their bytes and their text are known.
@Suite(.timeLimit(.minutes(1)))
struct MigraineModelStoreTests {
    @Test func aStoreInMemoryHoldsNothingAtFirstAndThenEachKindsModelKept() async throws {
        try await withTestContainer {
            Container.migraineModelStore.useProduction()
            let models: [PainKind.Category: StoredMigraineModel] = [
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: .insufficientData(.migraines(remaining: 3)),
                    trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
                    migrainesLogged: 3,
                    alert: HighRiskAlert(lastLevel: .high, lastSent: Date(timeIntervalSince1970: 1_797_300_000))
                ),
                PainKind.other(name: try PainName("Sinus pain")).category: StoredMigraineModel(
                    predictor: .insufficientData(.migraineHours),
                    trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
                    migrainesLogged: 6,
                    alert: HighRiskAlert(lastLevel: .low, lastSent: nil)
                )
            ]
            let sut = Container.migraineModelStore()

            let actualFirst = try await sut.models().execute()
            try await sut.keep(models).execute()
            let actual = try await sut.models().execute()

            #expect(actualFirst.isEmpty)
            #expect(actual == models)
        }
    }

    // Keeping replaces every kind kept: a kind left out is kept no more.
    @Test func keepingReplacesEveryKindKept() async throws {
        try await withTestContainer {
            Container.migraineModelStore.useProduction()
            let model = StoredMigraineModel(
                predictor: nil,
                trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
                migrainesLogged: 2,
                alert: HighRiskAlert()
            )
            let expected = [PainKind.headache.category: model]
            let sut = Container.migraineModelStore()

            try await sut.keep([PainKind.migraine.category: model, PainKind.backPain.category: model]).execute()
            try await sut.keep(expected).execute()
            let actual = try await sut.models().execute()

            #expect(actual == expected)
        }
    }

    @Test func aModelKeptInAFileReadsBackFromAnotherStoreOverTheFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let key = DataKey()
        let model = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 1,
            alert: HighRiskAlert()
        )

        let actual = try await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willReturn(key)
            Container.dataKeyStore.register { dataKeys }
            // Built directly: two stores over one file, as two launches make, where the factory gives one.
            try await _MigraineModelStore(.file(url), dataKeys: KeychainDataKey()).keep([PainKind.migraine.category: model]).execute()
            return try await _MigraineModelStore(.file(url), dataKeys: KeychainDataKey()).models().execute()[PainKind.migraine.category]
        }

        #expect(actual == model)
    }

    @Test func aStoreOverNoFileHoldsNoModel() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineRisk.model")

        let actual = try await withTestContainer {
            Container.migraineModelFileStore.useProduction()
            Container.dataKeyStore.register { MockDataKeyStore() }
            return try await Container.migraineModelFileStore(url).models().execute()[PainKind.migraine.category]
        }

        #expect(actual == nil)
    }

    // MT-35: the fitted model is health data, so no weight, mean or field name is in the file in the
    // clear, as text or as a double's bytes in either order.
    @Test func theFileHoldsTheModelSealedSoNoWeightOrMeanIsInItsBytes() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let weight = -2.75
        let mean = 1_013.25
        var weights = [Double](repeating: 0.5, count: 377)
        weights[2] = weight
        let model = StoredMigraineModel(
            predictor: .bayesianLogisticRegression(try JSONDecoder().decode(
                BayesianLogisticRegression.self,
                from: JSONSerialization.data(withJSONObject: [
                    "featureSet": "pressureAndConditions",
                    "means": [mean] + [Double](repeating: 0.25, count: 187),
                    "deviations": [Double](repeating: 1.5, count: 188),
                    "varies": [Bool](repeating: true, count: 376),
                    "weights": weights,
                    "precision": (0 ..< 377).flatMap { row in (0 ... row).map { $0 == row ? 4.0 : 0 } },
                    "usualProbability": 0.125
                ])
            )),
            trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
            migrainesLogged: 7,
            alert: HighRiskAlert()
        )
        let known: [Data] = [
            Data("2.75".utf8), Data("1013.25".utf8), Data("means".utf8), Data("weights".utf8),
            Data("bayesianLogisticRegression".utf8), Data("precision".utf8),
            withUnsafeBytes(of: weight.bitPattern.bigEndian) { Data($0) }, withUnsafeBytes(of: weight.bitPattern.littleEndian) { Data($0) },
            withUnsafeBytes(of: mean.bitPattern.bigEndian) { Data($0) }, withUnsafeBytes(of: mean.bitPattern.littleEndian) { Data($0) }
        ]

        let actual = try await withTestContainer {
            Container.migraineModelFileStore.useProduction()
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willReturn(DataKey())
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.migraineModelFileStore(url)
            try await sut.keep([PainKind.migraine.category: model]).execute()
            return (bytes: try Data(contentsOf: url), model: try await sut.models().execute()[PainKind.migraine.category])
        }

        #expect(actual.model == model)
        #expect(known.allSatisfy { actual.bytes.range(of: $0) == nil })
    }

    @Test func aModelSealedUnderAnotherKeyThrowsWrongDataKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let model = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 0),
            migrainesLogged: 0,
            alert: HighRiskAlert()
        )

        try await withTestContainer {
            Container.migraineModelFileStore.useProduction()
            // The key the model is sealed under, then another, as after the Keychain lost the first.
            let dataKeys = MockDataKeyStore()
            given(dataKeys)
                .dataKey().willReturn(DataKey())
                .dataKey().willReturn(DataKey())
                .dataKey(identifiedBy: .any).willThrow(.missing)
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.migraineModelFileStore(url)
            try await sut.keep([PainKind.migraine.category: model]).execute()

            await #expect(throws: MigraineModelStoreError.wrongDataKey) {
                try await sut.models().execute()[PainKind.migraine.category]
            }
        }
    }

    // Another of the person's devices shared a key that became the current one after the model was
    // kept: the model still opens under the key it names, and is kept again under the current one.
    @Test func aModelSealedUnderAnEarlierKeyStillHeldReadsBackAndIsKeptAgainUnderTheCurrentOne() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let model = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 0),
            migrainesLogged: 0,
            alert: HighRiskAlert()
        )
        let earlierKey = DataKey()
        let currentKey = DataKey()
        let expectedModels = [model, model]
        let expectedPrefixes = [earlierKey.identifier, currentKey.identifier]

        let (actualModels, actualPrefixes) = try await withTestContainer {
            Container.migraineModelFileStore.useProduction()
            let dataKeys = MockDataKeyStore()
            given(dataKeys)
                .dataKey().willReturn(earlierKey)
                .dataKey().willReturn(currentKey)
                .dataKey(identifiedBy: .value(earlierKey.identifier)).willReturn(earlierKey)
            Container.dataKeyStore.register { dataKeys }
            let sut = Container.migraineModelFileStore(url)
            try await sut.keep([PainKind.migraine.category: model]).execute()
            let firstPrefix = try Data(contentsOf: url).prefix(16)
            let first = try await sut.models().execute()[PainKind.migraine.category]
            try await sut.keep([PainKind.migraine.category: model]).execute()
            let secondPrefix = try Data(contentsOf: url).prefix(16)
            let second = try await sut.models().execute()[PainKind.migraine.category]
            return ([first, second], [Data(firstPrefix), Data(secondPrefix)])
        }

        #expect(actualModels == expectedModels)
        #expect(actualPrefixes == expectedPrefixes)
    }

    @Test func aModelChangedAfterItWasSealedThrowsDamaged() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let model = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 0),
            migrainesLogged: 0,
            alert: HighRiskAlert()
        )

        try await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willReturn(DataKey())
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            let sut = Container.migraineModelFileStore(url)
            try await sut.keep([PainKind.migraine.category: model]).execute()
            var bytes = try Data(contentsOf: url)
            bytes[bytes.count - 1] ^= 1
            try bytes.write(to: url)

            await #expect(throws: MigraineModelStoreError.damaged) {
                try await sut.models().execute()[PainKind.migraine.category]
            }
        }
    }

    // Sixteen bytes are too short to be anything sealed, whichever key they name: damaged, before the
    // key is compared.
    @Test func aFileHoldingNoMoreThanAKeysIdentifierThrowsDamaged() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let key = DataKey()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try DataKey().identifier.write(to: url)

        await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willReturn(key)
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            let sut = Container.migraineModelFileStore(url)

            await #expect(throws: MigraineModelStoreError.damaged) {
                try await sut.models().execute()[PainKind.migraine.category]
            }
        }
    }

    // A new key over a model sealed under a lost one would leave the history and the log beside it
    // sealed under a key no store has.
    @Test func aModelKeptWithNoDataKeyThrowsMissingDataKeyAndMakesNone() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(repeating: 7, count: 64).write(to: url)

        await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willThrow(DataKeyError.missing)
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            let sut = Container.migraineModelFileStore(url)

            await #expect(throws: MigraineModelStoreError.missingDataKey) {
                try await sut.models().execute()[PainKind.migraine.category]
            }
            verify(dataKeys).makeDataKey(for: .any).called(.never)
        }
    }

    @Test func theFirstModelKeptWithNoDataKeyMakesOne() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let key = DataKey()
        let model = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 0),
            migrainesLogged: 0,
            alert: HighRiskAlert()
        )

        let actual = try await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willThrow(DataKeyError.missing)
            given(dataKeys).makeDataKey(for: .any).willReturn(key)
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            try await Container.migraineModelFileStore(url).keep([PainKind.migraine.category: model]).execute()
            verify(dataKeys).makeDataKey(for: .value(.background)).called(.once)
            return try Data(contentsOf: url).prefix(16)
        }

        #expect(actual == key.identifier)
    }

    // Another store made the key between this one's read and its make: it is the one key.
    @Test func aKeyMadeByAnotherStoreMeanwhileIsTheOneUsed() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let key = DataKey()
        let model = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 0),
            migrainesLogged: 0,
            alert: HighRiskAlert()
        )

        let actual = try await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys)
                .dataKey().willThrow(DataKeyError.missing)
                .dataKey().willReturn(key)
                .makeDataKey(for: .any).willThrow(DataKeyError.alreadyExists)
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            try await Container.migraineModelFileStore(url).keep([PainKind.migraine.category: model]).execute()
            return try Data(contentsOf: url).prefix(16)
        }

        #expect(actual == key.identifier)
    }

    @Test func aDataKeyThatWillNotUnwrapThrowsCannotUnwrapDataKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineRisk.model")
        let model = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 0),
            migrainesLogged: 0,
            alert: HighRiskAlert()
        )

        await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willThrow(DataKeyError.cannotUnwrap)
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            let sut = Container.migraineModelFileStore(url)

            await #expect(throws: MigraineModelStoreError.cannotUnwrapDataKey) {
                try await sut.keep([PainKind.migraine.category: model]).execute()
            }
        }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aLockedKeychainThrowsDataKeyUnavailable() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineRisk.model")
        let model = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 0),
            migrainesLogged: 0,
            alert: HighRiskAlert()
        )

        await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willThrow(DataKeyError.locked)
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            let sut = Container.migraineModelFileStore(url)

            await #expect(throws: MigraineModelStoreError.dataKeyUnavailable) {
                try await sut.keep([PainKind.migraine.category: model]).execute()
            }
        }
    }

    @Test func aFileThatCannotBeReadThrowsCannotRead() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        // A directory where the file goes: it exists, and reading it as a file fails.
        let url = directory.appending(path: "MigraineRisk.model")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willReturn(DataKey())
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            let sut = Container.migraineModelFileStore(url)

            await #expect(throws: MigraineModelStoreError.cannotRead) {
                try await sut.models().execute()[PainKind.migraine.category]
            }
        }
    }

    @Test func aFileThatCannotBeWrittenThrowsCannotSave() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        // A file where the directory goes, so the directory can't be made.
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data().write(to: directory.appending(path: "blocked"))
        let url = directory.appending(path: "blocked/MigraineRisk.model")
        let model = StoredMigraineModel(
            predictor: .insufficientData(.migraines(remaining: 3)),
            trainedThrough: Date(timeIntervalSince1970: 0),
            migrainesLogged: 0,
            alert: HighRiskAlert()
        )

        await withTestContainer {
            let dataKeys = MockDataKeyStore()
            given(dataKeys).dataKey().willReturn(DataKey())
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            let sut = Container.migraineModelFileStore(url)

            await #expect(throws: MigraineModelStoreError.cannotSave) {
                try await sut.keep([PainKind.migraine.category: model]).execute()
            }
        }
    }

    // macOS keeps and reports the protection class as iOS does, and gives a new file its directory's
    // class, so the directory starts at another one; a simulator reports none.
    #if !targetEnvironment(simulator)
        @Test func theFileIsProtectedUntilTheFirstUnlockAndLeftOutOfBackups() async throws {
            let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appending(path: "MigraineRisk.model")
            let model = StoredMigraineModel(
                predictor: .insufficientData(.migraines(remaining: 3)),
                trainedThrough: Date(timeIntervalSince1970: 0),
                migrainesLogged: 0,
                alert: HighRiskAlert()
            )
            let expectedProtection = FileProtectionType.completeUntilFirstUserAuthentication
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )

            try await withTestContainer {
                let dataKeys = MockDataKeyStore()
                given(dataKeys).dataKey().willReturn(DataKey())
                Container.dataKeyStore.register { dataKeys }
                Container.migraineModelFileStore.useProduction()
                try await Container.migraineModelFileStore(url).keep([PainKind.migraine.category: model]).execute()
            }
            let actualProtection = try FileManager.default.attributesOfItem(atPath: url.path)[.protectionKey] as? FileProtectionType
            let actualExcluded = try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup

            #expect(actualProtection == expectedProtection)
            #expect(actualExcluded == true)
        }
    #endif
}
