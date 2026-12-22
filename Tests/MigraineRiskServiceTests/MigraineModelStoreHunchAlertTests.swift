import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import Testing
@testable import MigraineRiskService

// The hunches' alert records in the store in memory, beside the models, resolved through its factory.
@Suite(.timeLimit(.minutes(1)))
struct MigraineModelStoreHunchAlertTests {
    @Test func aStoreHoldsNoHunchAlertAtFirstAndThenTheOnesKept() async throws {
        try await withTestContainer {
            Container.migraineModelStore.useProduction()
            let expected = [
                UUID(uuidString: "00000000-0000-0000-0000-000000000001")!: Date(timeIntervalSince1970: 1_797_379_200),
                UUID(uuidString: "00000000-0000-0000-0000-000000000002")!: Date(timeIntervalSince1970: 1_797_300_000)
            ]
            let sut = Container.migraineModelStore()

            let actualFirst = try await sut.hunchAlerts().execute()
            try await sut.keepHunchAlerts(expected).execute()
            let actual = try await sut.hunchAlerts().execute()

            #expect(actualFirst.isEmpty)
            #expect(actual == expected)
        }
    }

    // A model fitted again mustn't forget a notification that went out within the day, nor a hunch's
    // record the models kept.
    @Test func keepingModelsKeepsTheHunchAlertsAndKeepingHunchAlertsKeepsTheModels() async throws {
        try await withTestContainer {
            Container.migraineModelStore.useProduction()
            let models = [
                PainKind.migraine.category: StoredMigraineModel(
                    predictor: nil,
                    trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
                    migrainesLogged: 2,
                    alert: HighRiskAlert()
                )
            ]
            let expectedAlerts = [UUID(uuidString: "00000000-0000-0000-0000-000000000003")!: Date(timeIntervalSince1970: 1_797_379_200)]
            let sut = Container.migraineModelStore()

            try await sut.keepHunchAlerts(expectedAlerts).execute()
            try await sut.keep(models).execute()
            let actualAlerts = try await sut.hunchAlerts().execute()
            try await sut.keepHunchAlerts([:]).execute()
            let actualModels = try await sut.models().execute()

            #expect(actualAlerts == expectedAlerts)
            #expect(actualModels == models)
        }
    }

    // A file written before hunches has no field for them: it reads as none sent.
    @Test func aFileWithoutHunchAlertsReadsAsNone() throws {
        let json = Data(#"{"models":[]}"#.utf8)

        let actual = try JSONDecoder().decode(StoredMigraineModels.self, from: json)

        #expect(actual.hunchAlerts.isEmpty)
        #expect(actual.models.isEmpty)
    }

    // None kept writes no field, so a file without hunches is as it was before them.
    @Test func modelsWithoutHunchAlertsEncodeWithoutTheField() throws {
        let expected = #"{"models":[]}"#

        let actual = String(bytes: try JSONEncoder().encode(StoredMigraineModels([:])), encoding: .utf8)

        #expect(actual == expected)
    }

    @Test func hunchAlertsReadBackAsWritten() throws {
        let expected = StoredMigraineModels([:], hunchAlerts: [
            UUID(uuidString: "00000000-0000-0000-0000-000000000004")!: Date(timeIntervalSince1970: 1_797_379_200),
            UUID(uuidString: "00000000-0000-0000-0000-000000000005")!: Date(timeIntervalSince1970: 1_797_300_000)
        ])

        let actual = try JSONDecoder().decode(StoredMigraineModels.self, from: JSONEncoder().encode(expected))

        #expect(actual == expected)
    }

    // The key can't be had for a moment as the models are kept, as before the first unlock: the
    // hunches' records beside them can't be read, so the models aren't written over them, and the
    // records read back once the key can be had again. Over a file, as in memory the key never fails.
    @Test func keepingModelsWhileTheHunchAlertsCantBeReadForNowWritesNothing() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let key = DataKey()
        let models = [
            PainKind.migraine.category: StoredMigraineModel(
                predictor: nil,
                trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
                migrainesLogged: 2,
                alert: HighRiskAlert()
            )
        ]
        let expectedAlerts = [UUID(uuidString: "00000000-0000-0000-0000-000000000006")!: Date(timeIntervalSince1970: 1_797_379_200)]

        try await withTestContainer {
            // The first call seals the records; the second, the read before the models are kept, fails.
            let dataKeys = MockDataKeyStore()
            given(dataKeys)
                .dataKey().willReturn(key)
                .dataKey().willThrow(DataKeyError.locked)
                .dataKey().willReturn(key)
            Container.dataKeyStore.register { dataKeys }
            Container.migraineModelFileStore.useProduction()
            let sut = Container.migraineModelFileStore(url)
            try await sut.keepHunchAlerts(expectedAlerts).execute()

            await #expect(throws: MigraineModelStoreError.dataKeyUnavailable) {
                try await sut.keep(models).execute()
            }
            let actualAlerts = try await sut.hunchAlerts().execute()
            let actualModels = try await sut.models().execute()

            #expect(actualAlerts == expectedAlerts)
            #expect(actualModels.isEmpty)
        }
    }

    // A file that can never be opened, sealed under a key no longer held, loses its records with its
    // models: the models kept replace it, with no hunch's record.
    @Test func keepingModelsOverAFileThatCanNeverBeOpenedKeepsNoHunchAlert() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineRiskServiceTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "MigraineRisk.model")
        let models = [
            PainKind.migraine.category: StoredMigraineModel(
                predictor: nil,
                trainedThrough: Date(timeIntervalSince1970: 1_797_379_200),
                migrainesLogged: 2,
                alert: HighRiskAlert()
            )
        ]
        let alerts = [UUID(uuidString: "00000000-0000-0000-0000-000000000007")!: Date(timeIntervalSince1970: 1_797_379_200)]

        let (actualModels, actualAlerts) = try await withTestContainer {
            let earlier = DataKey()
            let current = DataKey()
            let dataKeys = MockDataKeyStore()
            given(dataKeys)
                .dataKey().willReturn(earlier)
                .dataKey().willReturn(current)
                .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
            Container.dataKeyStore.register { dataKeys }
            // Built directly: two stores over one file, as two launches make, where the factory gives one.
            try await _MigraineModelStore(.file(url), dataKeys: KeychainDataKey()).keepHunchAlerts(alerts).execute()
            let sut = _MigraineModelStore(.file(url), dataKeys: KeychainDataKey())
            try await sut.keep(models).execute()
            return (try await sut.models().execute(), try await sut.hunchAlerts().execute())
        }

        #expect(actualModels == models)
        #expect(actualAlerts.isEmpty)
    }
}
